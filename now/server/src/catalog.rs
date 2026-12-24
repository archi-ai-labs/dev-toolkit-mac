//! The AI port's providers: the built-in ones merged with `~/.now-dashboard/ai.json` (src/ai/catalog.js).
//! Reading builds plain structs; changing the file works on the JSON as written, so unknown keys survive.

use crate::json::{self, Value};
use std::path::{Path, PathBuf};

/// The `anthropic-version` header of a provider that names none.
pub const ANTHROPIC_VERSION: &str = "2026-10-21";

pub const CAPABILITIES: [&str; 3] = ["language", "image", "video"];

#[derive(Debug, Clone, PartialEq)]
pub struct Model {
    pub id: String,
    pub upstream: String,
    pub capabilities: Vec<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Provider {
    pub id: String,
    pub mode: String,    // "key" | "local"
    pub adapter: String, // "openai" | "anthropic"
    pub base_url: String,
    pub api_key_env: Option<String>,
    pub vault: Option<String>,
    pub api_version: Option<String>,
    pub passthrough: bool,
    pub plugged: bool,
    pub builtin: bool,
    pub models: Vec<Model>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Catalog {
    pub providers: Vec<Provider>,
    pub ignored: Vec<(Option<String>, String)>,
}

fn model(id: &str) -> Model {
    Model { id: id.into(), upstream: id.into(), capabilities: vec!["language".into()] }
}

/// Must match BUILTIN in src/ai/catalog.js (test `builtin_matches_node` checks it when Node is around).
pub fn builtin() -> Vec<Provider> {
    let p = |id: &str, mode: &str, adapter: &str, base: &str, env: Option<&str>, models: Vec<Model>| Provider {
        id: id.into(),
        mode: mode.into(),
        adapter: adapter.into(),
        base_url: base.into(),
        api_key_env: env.map(Into::into),
        vault: None,
        api_version: None,
        passthrough: false,
        plugged: true,
        builtin: true,
        models,
    };
    let mut claude = p("claude", "key", "anthropic", "https://api.anthropic.com", Some("ANTHROPIC_API_KEY"), vec![model("claude-haiku-5-5")]);
    claude.api_version = Some(ANTHROPIC_VERSION.into());
    let mut local = p("local", "local", "openai", "http://127.0.0.1:11434/v1", None, vec![]);
    local.passthrough = true;
    let mut omlx = p("omlx", "local", "openai", "http://127.0.0.1:8000/v1", None, vec![]);
    omlx.passthrough = true;
    vec![
        p("openrouter", "key", "openai", "https://openrouter.ai/api/v1", Some("OPENROUTER_API_KEY"), vec![model("openrouter/free")]),
        p("groq", "key", "openai", "https://api.groq.com/openai/v1", Some("GROQ_API_KEY"),
          vec![model("openai/gpt-oss-120b"), model("openai/gpt-oss-20b"), model("qwen/qwen3.8-27b")]),
        claude,
        local,
        omlx,
    ]
}

/// Where oMLX listens on this Mac: the port in its own settings, `None` for the usual one above. That file also
/// holds keys: only the port number is taken. An address in ai.json always wins. Same as omlxBase in catalog.js.
fn omlx_base() -> Option<String> {
    let file = match std::env::var_os("OMLX_SETTINGS") {
        Some(p) if !p.is_empty() => PathBuf::from(p),
        _ => PathBuf::from(std::env::var_os("HOME")?).join(".omlx").join("settings.json"),
    };
    omlx_port(&std::fs::read_to_string(file).ok()?)
}
fn omlx_port(settings: &str) -> Option<String> {
    let doc = json::parse(settings).ok()?;
    let Value::Num(n) = doc.get("server")?.get("port")? else { return None };
    n.parse::<u16>().ok().filter(|p| *p > 0).map(|p| format!("http://127.0.0.1:{p}/v1"))
}

fn is_builtin(id: &str) -> bool {
    builtin().iter().any(|p| p.id == id)
}

pub fn config_path() -> PathBuf {
    match std::env::var_os("AI_CONFIG") {
        Some(p) if !p.is_empty() => PathBuf::from(p),
        _ => PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".now-dashboard").join("ai.json"),
    }
}

// ── Checks, the same regular expressions as catalog.js, written out ──────────────────────────────────────

/// /^[a-z][a-z0-9-]{0,31}$/
pub fn valid_id(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b.len() <= 32 && b[0].is_ascii_lowercase() && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'-')
}
/// /^[A-Z][A-Z0-9_]{0,63}$/
fn valid_env(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b.len() <= 64 && b[0].is_ascii_uppercase() && b.iter().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || *c == b'_')
}
/// /^[A-Z_][A-Z0-9_]{0,63}$/
fn valid_vault(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b.len() <= 64 && (b[0].is_ascii_uppercase() || b[0] == b'_') && b.iter().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || *c == b'_')
}
/// `ID.test(x || '')` on a JSON value: only a string can pass.
fn id_of(v: Option<&Value>) -> Option<&str> {
    v.and_then(Value::as_str).filter(|s| valid_id(s))
}

/// An http(s) URL without its trailing slashes; `None` otherwise (`new URL` plus a protocol check).
pub fn http_base(v: Option<&Value>) -> Option<String> {
    let s = v?.as_str()?;
    let rest = s.strip_prefix("http://").or_else(|| s.strip_prefix("https://"))
        .or_else(|| s.get(..7).filter(|p| p.eq_ignore_ascii_case("http://")).map(|_| &s[7..]))
        .or_else(|| s.get(..8).filter(|p| p.eq_ignore_ascii_case("https://")).map(|_| &s[8..]))?;
    let host = rest.split(['/', '?', '#']).next().unwrap_or("");
    if host.is_empty() || s.chars().any(|c| c.is_whitespace() || c.is_control()) {
        return None;
    }
    Some(s.trim_end_matches('/').to_string())
}

fn capabilities_of(raw: Option<&Value>) -> Option<Vec<String>> {
    let list = match raw.and_then(Value::as_arr) {
        Some(a) if !a.is_empty() => a,
        _ => return Some(vec!["language".into()]),
    };
    let mut caps: Vec<String> = Vec::new();
    for c in list.iter().filter_map(Value::as_str) {
        if CAPABILITIES.contains(&c) && !caps.iter().any(|x| x == c) {
            caps.push(c.into());
        }
    }
    (!caps.is_empty()).then_some(caps)
}

pub fn model_of(raw: &Value) -> Option<Model> {
    let id = raw.get("id")?.as_str()?.trim();
    if id.is_empty() {
        return None;
    }
    let capabilities = capabilities_of(raw.get("capabilities"))?;
    let upstream = raw.get("upstream").and_then(Value::as_str).map(str::trim).filter(|s| !s.is_empty()).unwrap_or(id);
    Some(Model { id: id.into(), upstream: upstream.into(), capabilities })
}

pub fn model_json(m: &Model) -> Value {
    Value::obj().with("id", Value::str(&m.id)).with("upstream", Value::str(&m.upstream)).with("capabilities", Value::strs(&m.capabilities))
}

pub fn fresh_provider(raw: &Value) -> Result<Provider, String> {
    if !raw.is_obj() {
        return Err("mục không phải object".into());
    }
    let Some(id) = id_of(raw.get("id")) else {
        return Err("id chỉ gồm chữ thường, số và dấu gạch, bắt đầu bằng chữ".into());
    };
    let mode = raw.get("mode").and_then(Value::as_str).filter(|m| *m == "key" || *m == "local").ok_or("mode phải là key hoặc local")?;
    let adapter = raw.get("adapter").and_then(Value::as_str).filter(|a| *a == "openai" || *a == "anthropic").ok_or("adapter phải là openai hoặc anthropic")?;
    let base_url = http_base(raw.get("baseUrl")).ok_or("baseUrl phải là http(s)")?;
    let env = raw.get("apiKeyEnv").and_then(Value::as_str).filter(|e| valid_env(e));
    if mode == "key" && env.is_none() {
        return Err("nguồn key cần apiKeyEnv dạng TEN_BIEN".into());
    }
    if mode == "local" && raw.get("apiKeyEnv").is_some_and(Value::truthy) {
        return Err("nguồn local không khai apiKeyEnv".into());
    }
    let vault = raw.get("vault");
    if let Some(v) = vault {
        if v.as_str() != Some("") && !v.as_str().is_some_and(valid_vault) {
            return Err("tên trong Két phải dạng TEN_BIEN".into());
        }
    }
    let Some(list) = raw.get("models").and_then(Value::as_arr) else {
        return Err("models phải là một mảng".into());
    };
    let mut models = Vec::new();
    for item in list {
        models.push(model_of(item).ok_or_else(|| format!("model không hợp lệ trong {id}"))?);
    }
    Ok(Provider {
        id: id.into(),
        mode: mode.into(),
        adapter: adapter.into(),
        base_url,
        api_key_env: if mode == "key" { env.map(Into::into) } else { None },
        vault: if mode == "key" { vault.and_then(Value::as_str).filter(|s| !s.is_empty()).map(Into::into) } else { None },
        api_version: raw.get("apiVersion").and_then(Value::as_str).map(Into::into),
        passthrough: raw.get("passthrough").is_some_and(Value::is_true),
        plugged: !raw.get("plugged").is_some_and(Value::is_false),
        builtin: false,
        models,
    })
}

fn apply_override(existing: &mut Provider, raw: &Value, ignored: &mut Vec<(Option<String>, String)>) {
    let id = Some(existing.id.clone());
    let wants_mode = raw.has("mode");
    let wants_env = raw.has("apiKeyEnv");
    if wants_mode || wants_env {
        let mode = if wants_mode { raw.get("mode").and_then(Value::as_str) } else { Some(existing.mode.as_str()) };
        match mode {
            Some("local") => {
                if wants_env && raw.get("apiKeyEnv").is_some_and(Value::truthy) {
                    ignored.push((id.clone(), "nguồn local không khai apiKeyEnv".into()));
                } else {
                    existing.mode = "local".into();
                    existing.api_key_env = None;
                }
            }
            Some("key") => {
                let env = if wants_env { raw.get("apiKeyEnv").and_then(Value::as_str).map(String::from) } else { existing.api_key_env.clone() };
                match env.filter(|e| valid_env(e)) {
                    Some(e) => {
                        existing.mode = "key".into();
                        existing.api_key_env = Some(e);
                    }
                    None => ignored.push((id.clone(), "nguồn key cần apiKeyEnv dạng TEN_BIEN".into())),
                }
            }
            _ => ignored.push((id.clone(), "mode phải là key hoặc local".into())),
        }
    }
    if let Some(a) = raw.get("adapter") {
        match a.as_str() {
            Some(a @ ("openai" | "anthropic")) => existing.adapter = a.into(),
            _ => ignored.push((id, "adapter phải là openai hoặc anthropic".into())),
        }
    }
}

fn replace_models(existing: &mut Provider, incoming: &[Value]) -> Result<Vec<Model>, String> {
    let mut models = Vec::new();
    for item in incoming {
        models.push(model_of(item).ok_or_else(|| format!("model không hợp lệ khi ghi đè {}", existing.id))?);
    }
    if existing.mode == "key" && models.is_empty() {
        return Err("nguồn dùng khóa cần ít nhất một model".into());
    }
    if existing.mode == "local" {
        existing.passthrough = models.is_empty();
    }
    Ok(models)
}

pub fn merge(doc: Option<&Value>, omlx: Option<String>) -> Catalog {
    let mut providers = builtin();
    if let (Some(base), Some(p)) = (omlx, providers.iter_mut().find(|p| p.id == "omlx")) {
        p.base_url = base;
    }
    let mut ignored = Vec::new();
    let empty = Vec::new();
    let list = doc.and_then(|d| d.get("providers")).and_then(Value::as_arr).unwrap_or(&empty);
    for raw in list {
        let id = raw.get("id").and_then(Value::as_str).map(String::from);
        if let Some(existing) = id.as_deref().and_then(|id| providers.iter_mut().find(|p| p.id == id)) {
            apply_override(existing, raw, &mut ignored);
            if raw.has("baseUrl") {
                match http_base(raw.get("baseUrl")) {
                    Some(b) => existing.base_url = b,
                    None => ignored.push((id.clone(), "baseUrl ghi đè không phải http(s) — giữ địa chỉ cũ".into())),
                }
            }
            if let Some(m) = raw.get("models") {
                match m.as_arr() {
                    None => ignored.push((id.clone(), "models ghi đè phải là mảng".into())),
                    Some(list) => match replace_models(existing, list) {
                        Ok(models) => existing.models = models,
                        Err(e) => ignored.push((id.clone(), e)),
                    },
                }
            }
            match raw.get("passthrough") {
                Some(Value::Bool(b)) => existing.passthrough = *b,
                _ => {}
            }
            match raw.get("plugged") {
                Some(Value::Bool(b)) => existing.plugged = *b,
                _ => {}
            }
            if let Some(v) = raw.get("vault") {
                match v.as_str() {
                    Some("") => existing.vault = Some(String::new()),
                    Some(s) if valid_vault(s) => existing.vault = Some(s.into()),
                    _ => ignored.push((id.clone(), "tên trong Két phải dạng TEN_BIEN".into())),
                }
            }
            continue;
        }
        match fresh_provider(raw) {
            Ok(p) => providers.push(p),
            Err(e) => ignored.push((id, e)),
        }
    }
    Catalog { providers, ignored }
}

pub fn load(file: &Path) -> Catalog {
    let Ok(text) = std::fs::read_to_string(file) else {
        return merge(None, omlx_base()); // missing (an unreadable file reads as missing too)
    };
    match json::parse(&text) {
        Ok(doc) => merge(Some(&doc), omlx_base()),
        Err(e) => {
            let mut cat = merge(None, omlx_base());
            cat.ignored.push((None, format!("không đọc được file cấu hình: {e}")));
            cat
        }
    }
}

pub struct Found<'a> {
    pub provider: &'a Provider,
    pub public_id: String,
    pub upstream: String,
}

pub fn find_model<'a>(cat: &'a Catalog, model_id: &str) -> Option<Found<'a>> {
    if model_id.is_empty() {
        return None;
    }
    for p in cat.providers.iter().filter(|p| p.plugged) {
        if let Some(m) = p.models.iter().find(|m| m.id == model_id) {
            return Some(Found { provider: p, public_id: m.id.clone(), upstream: m.upstream.clone() });
        }
    }
    let slash = model_id.find('/').filter(|&i| i > 0)?;
    let (prefix, upstream) = (&model_id[..slash], &model_id[slash + 1..]);
    let p = cat.providers.iter().find(|p| p.plugged && p.id == prefix && p.passthrough && p.mode == "local")?;
    if upstream.is_empty() {
        return None;
    }
    Some(Found { provider: p, public_id: model_id.into(), upstream: upstream.into() })
}

// ── Changing ai.json ───────────────────────────────────────────────────────────────────────────────────

#[derive(Debug)]
pub struct Fail {
    pub status: u16,
    pub message: String,
}
fn fail(status: u16, message: impl Into<String>) -> Fail {
    Fail { status, message: message.into() }
}

fn read_doc(file: &Path) -> Result<Value, Fail> {
    let Ok(text) = std::fs::read_to_string(file) else {
        return Ok(Value::obj().with("providers", Value::Arr(vec![])));
    };
    let mut doc = json::parse(&text).map_err(|e| fail(400, format!("không đọc được file cấu hình: {e}")))?;
    if !doc.is_obj() {
        return Err(fail(400, "file cấu hình không phải object"));
    }
    if doc.get("providers").and_then(Value::as_arr).is_none() {
        doc.set("providers", Value::Arr(vec![]));
    }
    Ok(doc)
}

fn write_doc(file: &Path, doc: &Value) -> Result<(), Fail> {
    let io = |e: std::io::Error| fail(500, e.to_string());
    if let Some(dir) = file.parent() {
        std::fs::create_dir_all(dir).map_err(io)?;
    }
    let tmp = PathBuf::from(format!("{}.{}.tmp", file.display(), std::process::id()));
    std::fs::write(&tmp, doc.to_pretty() + "\n").map_err(io)?;
    std::fs::rename(&tmp, file).map_err(io)
}

fn providers_mut(doc: &mut Value) -> &mut Vec<Value> {
    match doc.get_mut("providers") {
        Some(Value::Arr(a)) => a,
        _ => unreachable!("read_doc makes providers an array"),
    }
}

fn entry_index(list: &[Value], id: &str) -> Option<usize> {
    list.iter().position(|p| p.get("id").and_then(Value::as_str) == Some(id))
}

/// The entry for `id`, added as `{id}` when the file has none yet.
fn entry_mut<'a>(doc: &'a mut Value, id: &str) -> &'a mut Value {
    let list = providers_mut(doc);
    let i = entry_index(list, id).unwrap_or_else(|| {
        list.push(Value::obj().with("id", Value::str(id)));
        list.len() - 1
    });
    &mut list[i]
}

fn stored_provider(p: &Provider) -> Value {
    let mut v = Value::obj()
        .with("id", Value::str(&p.id))
        .with("mode", Value::str(&p.mode))
        .with("adapter", Value::str(&p.adapter))
        .with("baseUrl", Value::str(&p.base_url));
    if let Some(e) = &p.api_key_env {
        v.set("apiKeyEnv", Value::str(e));
    }
    if let Some(s) = &p.vault {
        v.set("vault", Value::str(s));
    }
    if let Some(s) = &p.api_version {
        if !s.is_empty() {
            v.set("apiVersion", Value::str(s));
        }
    }
    if p.passthrough {
        v.set("passthrough", Value::Bool(true));
    }
    if !p.plugged {
        v.set("plugged", Value::Bool(false));
    }
    v.with("models", Value::Arr(p.models.iter().map(model_json).collect()))
}

pub fn save_node(file: &Path, raw: &Value) -> Result<Provider, Fail> {
    if !raw.is_obj() {
        return Err(fail(400, "mục không phải object"));
    }
    let mut body = raw.clone();
    body.remove("apiKey");
    let has_models = body.get("models").and_then(Value::as_arr).is_some_and(|m| !m.is_empty());
    match body.get("mode").and_then(Value::as_str) {
        Some("key") if !has_models => return Err(fail(400, "nguồn dùng khóa cần ít nhất một model")),
        Some("local") if !has_models => {
            body.set("models", Value::Arr(vec![]));
            body.set("passthrough", Value::Bool(true));
        }
        _ => {}
    }
    if body.get("id").and_then(Value::as_str).is_some_and(is_builtin) {
        return Err(fail(409, "nguồn có sẵn chỉ cắm hoặc gỡ, không tạo lại"));
    }
    let p = fresh_provider(&body).map_err(|e| fail(400, e))?;
    let mut doc = read_doc(file)?;
    if entry_index(providers_mut(&mut doc), &p.id).is_some() {
        return Err(fail(409, "đã có node này"));
    }
    providers_mut(&mut doc).push(stored_provider(&p));
    write_doc(file, &doc)?;
    Ok(p)
}

pub fn set_plugged(file: &Path, id: &str, plugged: bool) -> Result<Value, Fail> {
    if !valid_id(id) || !load(file).providers.iter().any(|p| p.id == id) {
        return Err(fail(404, "không có node này"));
    }
    let mut doc = read_doc(file)?;
    entry_mut(&mut doc, id).set("plugged", Value::Bool(plugged));
    write_doc(file, &doc)?;
    Ok(Value::obj().with("ok", Value::Bool(true)).with("id", Value::str(id)).with("plugged", Value::Bool(plugged)))
}

pub fn update_node(file: &Path, id: &str, raw: &Value) -> Result<Value, Fail> {
    if !valid_id(id) {
        return Err(fail(404, "không có node này"));
    }
    if !raw.is_obj() {
        return Err(fail(400, "mục không phải object"));
    }
    let Some(current) = load(file).providers.into_iter().find(|p| p.id == id) else {
        return Err(fail(404, "không có node này"));
    };
    let mut doc = read_doc(file)?;
    let entry = entry_mut(&mut doc, id);
    if raw.has("baseUrl") {
        let base = http_base(raw.get("baseUrl")).ok_or_else(|| fail(400, "baseUrl phải là http(s)"))?;
        entry.set("baseUrl", Value::str(base));
    }
    if let Some(v) = raw.get("vault") {
        if current.mode != "key" {
            return Err(fail(400, "nguồn local không gắn khóa"));
        }
        if v.as_str() != Some("") && !v.as_str().is_some_and(valid_vault) {
            return Err(fail(400, "tên trong Két phải dạng TEN_BIEN"));
        }
        entry.set("vault", v.clone());
    }
    if let Some(m) = raw.get("models") {
        let list = m.as_arr().ok_or_else(|| fail(400, "models phải là một mảng"))?;
        if current.mode == "key" && list.is_empty() {
            return Err(fail(400, "nguồn dùng khóa cần ít nhất một model"));
        }
        let mut models = Vec::new();
        for item in list {
            models.push(model_of(item).ok_or_else(|| fail(400, "model không hợp lệ"))?);
        }
        let empty = models.is_empty();
        entry.set("models", Value::Arr(models.iter().map(model_json).collect()));
        if current.mode == "local" {
            entry.set("passthrough", Value::Bool(empty));
        }
    }
    write_doc(file, &doc)?;
    Ok(Value::obj().with("ok", Value::Bool(true)).with("id", Value::str(id)))
}

pub fn remove_node(file: &Path, id: &str) -> Result<Value, Fail> {
    if !valid_id(id) {
        return Err(fail(404, "không có node này"));
    }
    if is_builtin(id) {
        return Err(fail(400, "nguồn có sẵn không xoá được, chỉ gỡ khỏi cổng"));
    }
    let mut doc = read_doc(file)?;
    let list = providers_mut(&mut doc);
    let before = list.len();
    list.retain(|p| p.get("id").and_then(Value::as_str) != Some(id));
    if list.len() == before {
        return Err(fail(404, "không có node này"));
    }
    write_doc(file, &doc)?;
    Ok(Value::obj().with("ok", Value::Bool(true)).with("id", Value::str(id)))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cat(doc: &str) -> Catalog {
        merge(Some(&json::parse(doc).unwrap()), None)
    }

    #[test]
    fn builtins_and_checks() {
        let c = merge(None, None);
        assert_eq!(c.providers.iter().map(|p| p.id.as_str()).collect::<Vec<_>>(), ["openrouter", "groq", "claude", "local", "omlx"]);
        assert!(valid_id("my-node1") && !valid_id("1x") && !valid_id("A") && !valid_id(&"a".repeat(33)));
        assert!(valid_env("MY_KEY") && !valid_env("_X") && valid_vault("_X") && !valid_vault("x"));
        assert_eq!(http_base(Some(&Value::str("https://x.io/v1//"))).as_deref(), Some("https://x.io/v1"));
        assert!(http_base(Some(&Value::str("ftp://x"))).is_none() && http_base(Some(&Value::str("http://"))).is_none());
    }

    /// Node still reads the same ai.json (MCP's config tools): its BUILTIN list must say what ours says.
    #[test]
    fn builtin_matches_node() {
        let js = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../src/ai/catalog.js")).unwrap();
        let start = js.find("export const BUILTIN").unwrap();
        let block = &js[start..start + js[start..].find("\n];").unwrap()];
        let quoted = |s: &str| format!("'{s}'");
        let mut expected = 0;
        for p in builtin() {
            let mut words = vec![p.id.clone(), p.mode.clone(), p.adapter.clone(), p.base_url.clone()];
            words.extend(p.api_key_env.clone());
            words.extend(p.models.iter().flat_map(|m| [m.id.clone(), m.upstream.clone()]));
            for w in words {
                assert!(block.contains(&quoted(&w)), "catalog.js BUILTIN has no {w}");
            }
            expected += 1 + p.models.len();
        }
        assert!(block.contains("apiVersion: ANTHROPIC_VERSION") && js.contains(&format!("export const ANTHROPIC_VERSION = '{ANTHROPIC_VERSION}'")),
            "catalog.js has another ANTHROPIC_VERSION");
        // Every provider and model in Node's list is one of ours: count the `id:` lines.
        assert_eq!(block.matches(" id: '").count(), expected, "catalog.js BUILTIN has a provider or model Rust lacks");
    }

    #[test]
    fn overrides_and_fresh_nodes() {
        let c = cat(r#"{"providers":[
            {"id":"groq","plugged":false,"models":[{"id":"m","capabilities":["image","bogus"]}]},
            {"id":"local","models":[{"id":"llama"}]},
            {"id":"claude","mode":"local","apiKeyEnv":"X"},
            {"id":"mine","mode":"key","adapter":"openai","baseUrl":"https://a.b/v1/","apiKeyEnv":"MINE_KEY","models":[{"id":"x","upstream":" y "}]},
            {"id":"Bad"}]}"#);
        let groq = &c.providers[1];
        assert!(!groq.plugged && groq.models[0].capabilities == ["image"]);
        assert!(!c.providers[3].passthrough && c.providers[3].models[0].id == "llama");
        assert_eq!(c.providers[2].mode, "key"); // refused: local with apiKeyEnv
        let mine = c.providers.iter().find(|p| p.id == "mine").unwrap();
        assert_eq!((mine.base_url.as_str(), mine.models[0].upstream.as_str()), ("https://a.b/v1", "y"));
        assert_eq!(c.ignored.len(), 2);
        assert_eq!(c.ignored[1], (Some("Bad".into()), "id chỉ gồm chữ thường, số và dấu gạch, bắt đầu bằng chữ".into()));
    }

    #[test]
    fn omlx_beside_ollama() {
        assert_eq!(omlx_port(r#"{"server":{"port":8123},"auth":{"api_key":"x"}}"#).as_deref(), Some("http://127.0.0.1:8123/v1"));
        for bad in [r#"{"server":{"port":0}}"#, r#"{"server":{"port":70000}}"#, r#"{"server":{"port":"8123"}}"#, r#"{"server":{"port":8123.5}}"#, "{}", "["] {
            assert_eq!(omlx_port(bad), None, "{bad}");
        }
        let at = Some("http://127.0.0.1:8123/v1".to_string());
        let c = merge(None, at.clone());
        let (a, b) = (find_model(&c, "local/gemma").unwrap(), find_model(&c, "omlx/gemma").unwrap());
        assert_eq!((a.provider.base_url.as_str(), a.upstream.as_str()), ("http://127.0.0.1:11434/v1", "gemma"));
        assert_eq!((b.provider.base_url.as_str(), b.upstream.as_str()), ("http://127.0.0.1:8123/v1", "gemma"));
        let own = json::parse(r#"{"providers":[{"id":"omlx","baseUrl":"http://127.0.0.1:9000/v1"}]}"#).unwrap();
        assert_eq!(find_model(&merge(Some(&own), at), "omlx/gemma").unwrap().provider.base_url, "http://127.0.0.1:9000/v1");
    }

    #[test]
    fn finds_models() {
        let c = merge(None, None);
        assert_eq!(find_model(&c, "openai/gpt-oss-20b").unwrap().provider.id, "groq");
        let local = find_model(&c, "local/llama3").unwrap();
        assert_eq!((local.provider.id.as_str(), local.upstream.as_str()), ("local", "llama3"));
        assert!(find_model(&c, "groq/x").is_none() && find_model(&c, "local/").is_none() && find_model(&c, "").is_none());
    }

    #[test]
    fn file_changes_keep_unknown_keys() {
        let dir = std::env::temp_dir().join(format!("now-server-test-{}", std::process::id()));
        let file = dir.join("ai.json");
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(&file, r#"{"note":"mine","providers":[{"id":"groq","extra":1}]}"#).unwrap();
        set_plugged(&file, "groq", false).unwrap();
        let body = json::parse(r#"{"id":"lan","mode":"local","adapter":"openai","baseUrl":"http://10.0.0.2:8080/v1","apiKey":"secret"}"#).unwrap();
        save_node(&file, &body).unwrap();
        assert_eq!(save_node(&file, &body).err().unwrap().status, 409);
        update_node(&file, "lan", &json::parse(r#"{"models":[{"id":"q"}]}"#).unwrap()).unwrap();
        let text = std::fs::read_to_string(&file).unwrap();
        assert_eq!(text, "{\n  \"note\": \"mine\",\n  \"providers\": [\n    {\n      \"id\": \"groq\",\n      \"extra\": 1,\n      \"plugged\": false\n    },\n    {\n      \"id\": \"lan\",\n      \"mode\": \"local\",\n      \"adapter\": \"openai\",\n      \"baseUrl\": \"http://10.0.0.2:8080/v1\",\n      \"passthrough\": false,\n      \"models\": [\n        {\n          \"id\": \"q\",\n          \"upstream\": \"q\",\n          \"capabilities\": [\n            \"language\"\n          ]\n        }\n      ]\n    }\n  ]\n}\n");
        assert!(!text.contains("secret"));
        remove_node(&file, "lan").unwrap();
        assert_eq!(remove_node(&file, "lan").err().unwrap().status, 404);
        assert_eq!(remove_node(&file, "groq").err().unwrap().status, 400);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
