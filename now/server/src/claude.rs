//! OpenAI chat to and from Claude's Messages API (src/ai/anthropic.js, sse.js), for callers of `/v1/chat/completions`
//! that pick a Claude model. What Claude has no equal for is refused by name, never dropped in silence; only fields
//! that cannot change the answer are let go (`HARMLESS`). Callers that want all of Claude use `/v1/messages`.

use crate::json::{self, num, Value};

/// Hints and bookkeeping for the caller's own account: without them the answer is still what was asked for.
const HARMLESS: [&str; 10] = [
    "user", "metadata", "store", "service_tier", "seed", "prediction", "safety_identifier", "prompt_cache_key",
    "prompt_cache_retention", "verbosity",
];
const TRANSLATED: [&str; 12] = [
    "model", "messages", "max_tokens", "max_completion_tokens", "stream", "stream_options", "response_format", "tools",
    "tool_choice", "parallel_tool_calls", "stop", "reasoning_effort",
];

/// Fields Claude does not have, let through only at the value that means "as usual".
fn is_default(key: &str, v: &Value) -> bool {
    match key {
        "n" | "temperature" | "top_p" => v.number() == 1.0,
        "presence_penalty" | "frequency_penalty" | "top_logprobs" => v.number() == 0.0,
        "logprobs" => v.is_false(),
        "logit_bias" => matches!(v, Value::Obj(o) if o.is_empty()),
        "modalities" => matches!(v.as_arr(), Some(a) if a.len() == 1 && a[0].as_str() == Some("text")),
        _ => false,
    }
}

fn kind_of(v: &Value) -> Option<&str> {
    v.get("type").and_then(Value::as_str)
}
/// `Some` for a field that is there and not null.
fn given<'a>(v: &'a Value, key: &str) -> Option<&'a Value> {
    v.get(key).filter(|x| !matches!(x, Value::Null))
}
fn typed(kind: &str) -> Value {
    Value::obj().with("type", Value::str(kind))
}

// ── Request ──────────────────────────────────────────────────────────────────────────────────────────────

/// The content of one message: plain text as long as that is all there is, else Claude's blocks.
enum Content {
    Text(String),
    Blocks(Vec<Value>),
}

impl Content {
    fn is_empty(&self) -> bool {
        match self {
            Content::Text(t) => t.is_empty(),
            Content::Blocks(b) => b.is_empty(),
        }
    }
    fn blocks(self) -> Vec<Value> {
        match self {
            Content::Text(t) if t.is_empty() => vec![],
            Content::Text(t) => vec![typed("text").with("text", Value::Str(t))],
            Content::Blocks(b) => b,
        }
    }
    fn value(self) -> Value {
        match self {
            Content::Text(t) => Value::Str(t),
            Content::Blocks(b) => Value::Arr(b),
        }
    }
    /// Claude wants turns to alternate, so two messages in a row from one side become one.
    fn join(self, next: Content) -> Content {
        match (self, next) {
            (Content::Text(a), Content::Text(b)) => Content::Text(a + "\n" + &b),
            (a, b) => {
                let mut all = a.blocks();
                all.extend(b.blocks());
                Content::Blocks(all)
            }
        }
    }
}

fn image_block(part: &Value) -> Result<Value, String> {
    let at = part.get("image_url");
    let url = at.and_then(|i| i.as_str().or_else(|| i.get("url").and_then(Value::as_str))).filter(|u| !u.is_empty());
    let url = url.ok_or("image_url thiếu địa chỉ. Claude nhận chữ và ảnh.")?;
    let source = match url.strip_prefix("data:") {
        Some(data) => {
            let (kind, bytes) = data.split_once(";base64,").ok_or("Ảnh dạng data: phải là base64.")?;
            let kind = kind.split(';').next().unwrap_or("");
            typed("base64").with("media_type", Value::str(kind)).with("data", Value::str(bytes))
        }
        None if url.starts_with("http://") || url.starts_with("https://") => typed("url").with("url", Value::str(url)),
        None => return Err("Địa chỉ ảnh phải là http(s) hoặc data:.".into()),
    };
    Ok(typed("image").with("source", source))
}

fn content_of(content: Option<&Value>, images: bool) -> Result<Content, String> {
    let parts = match content {
        Some(Value::Str(s)) => return Ok(Content::Text(s.clone())),
        Some(Value::Arr(parts)) => parts,
        _ => return Err("content không đọc được".into()),
    };
    let mut text = String::new(); // since the last image
    let mut blocks = Vec::new();
    for part in parts {
        let words = part.as_str().or_else(|| match kind_of(part) {
            Some("text") => part.get("text").and_then(Value::as_str),
            Some("refusal") => part.get("refusal").and_then(Value::as_str),
            _ => None,
        });
        match words {
            Some(w) => text.push_str(w),
            None if images && kind_of(part) == Some("image_url") => {
                blocks.extend(Content::Text(std::mem::take(&mut text)).blocks());
                blocks.push(image_block(part)?);
            }
            None => {
                let kind = kind_of(part).unwrap_or("?");
                let takes = if images { "chữ và ảnh" } else { "chữ" };
                return Err(format!("Nội dung kiểu \"{kind}\" không dùng được ở đây với Claude, chỉ nhận {takes}."));
            }
        }
    }
    if blocks.is_empty() {
        return Ok(Content::Text(text));
    }
    blocks.extend(Content::Text(text).blocks());
    Ok(Content::Blocks(blocks))
}

fn assistant_content(m: &Value) -> Result<Content, String> {
    if given(m, "function_call").is_some() {
        return Err("function_call là dạng cũ. Dùng tool_calls.".into());
    }
    let calls = match given(m, "tool_calls") {
        Some(Value::Arr(calls)) if !calls.is_empty() => calls,
        None | Some(Value::Arr(_)) => return content_of(m.get("content"), false),
        Some(_) => return Err("tool_calls phải là một mảng.".into()),
    };
    let mut blocks = match given(m, "content") {
        Some(c) => content_of(Some(c), false)?.blocks(),
        None => vec![],
    };
    for call in calls {
        let f = call.get("function");
        let id = call.get("id").and_then(Value::as_str).filter(|s| !s.is_empty());
        let name = f.and_then(|f| f.get("name")).and_then(Value::as_str).filter(|s| !s.is_empty());
        let (Some(id), Some(name)) = (id, name) else { return Err("tool_calls thiếu id hoặc function.name.".into()) };
        let args = f.and_then(|f| f.get("arguments")).and_then(Value::as_str).unwrap_or("");
        let input = if args.trim().is_empty() { Ok(Value::obj()) } else { json::parse(args) };
        let input = input.ok().filter(Value::is_obj).ok_or_else(|| format!("arguments của tool \"{name}\" không phải object JSON."))?;
        blocks.push(typed("tool_use").with("id", Value::str(id)).with("name", Value::str(name)).with("input", input));
    }
    Ok(Content::Blocks(blocks))
}

fn tool_result(m: &Value) -> Result<Content, String> {
    let id = m.get("tool_call_id").and_then(Value::as_str).filter(|s| !s.is_empty()).ok_or("Tin nhắn role \"tool\" thiếu tool_call_id.")?;
    let mut block = typed("tool_result").with("tool_use_id", Value::str(id));
    let content = content_of(m.get("content"), true)?;
    if !content.is_empty() {
        block.set("content", content.value());
    }
    Ok(Content::Blocks(vec![block]))
}

fn tools_of(list: &Value) -> Result<Vec<Value>, String> {
    let mut out = Vec::new();
    for t in list.as_arr().ok_or("tools phải là một mảng.")? {
        let kind = kind_of(t).unwrap_or("?");
        if kind != "function" {
            return Err(format!("Tool kiểu \"{kind}\" không dùng được với Claude ở đường này, chỉ nhận \"function\"."));
        }
        let f = t.get("function");
        let name = f.and_then(|f| f.get("name")).and_then(Value::as_str).filter(|s| !s.is_empty()).ok_or("Tool thiếu function.name.")?;
        let mut tool = Value::obj().with("name", Value::str(name));
        if let Some(d) = f.and_then(|f| given(f, "description")) {
            tool.set("description", d.clone());
        }
        let schema = f.and_then(|f| given(f, "parameters")).filter(|p| !matches!(p, Value::Obj(o) if o.is_empty())).cloned();
        tool.set("input_schema", schema.unwrap_or_else(|| typed("object").with("properties", Value::obj())));
        if f.and_then(|f| f.get("strict")).is_some_and(Value::is_true) {
            tool.set("strict", Value::Bool(true));
        }
        out.push(tool);
    }
    Ok(out)
}

fn tool_choice(openai: &Value, has_tools: bool) -> Result<Option<Value>, String> {
    let mut choice = match given(openai, "tool_choice") {
        None => None,
        Some(Value::Str(s)) if s == "auto" || s == "none" => Some(typed(s)),
        Some(Value::Str(s)) if s == "required" => Some(typed("any")),
        Some(c) => {
            let name = c.get("function").and_then(|f| f.get("name")).and_then(Value::as_str).filter(|_| kind_of(c) == Some("function"));
            Some(typed("tool").with("name", Value::str(name.ok_or("tool_choice phải là auto, none, required hoặc một function.")?)))
        }
    };
    if !has_tools {
        return match choice.as_ref().and_then(kind_of) {
            Some("any" | "tool") => Err("tool_choice bắt gọi tool nhưng không có tools.".into()),
            _ => Ok(None),
        };
    }
    if openai.get("parallel_tool_calls").is_some_and(Value::is_false) && choice.as_ref().and_then(kind_of) != Some("none") {
        choice = Some(choice.unwrap_or_else(|| typed("auto")).with("disable_parallel_tool_use", Value::Bool(true)));
    }
    Ok(choice)
}

pub fn to_anthropic_body(openai: &Value, upstream_model: &str) -> Result<Value, String> {
    let messages = openai.get("messages").and_then(Value::as_arr).ok_or("Thiếu messages.")?;
    if let Value::Obj(fields) = openai {
        for (k, v) in fields {
            let known = TRANSLATED.contains(&k.as_str()) || HARMLESS.contains(&k.as_str());
            if !known && !matches!(v, Value::Null) && !is_default(k, v) {
                return Err(format!("Claude không nhận \"{k}\" ở đường này. Bỏ trường đó, hoặc gọi POST /v1/messages."));
            }
        }
    }
    let mut system: Vec<String> = Vec::new();
    let mut out: Vec<(&str, Content)> = Vec::new();
    for m in messages {
        let role = m.get("role");
        let (side, content) = match role.and_then(Value::as_str) {
            Some("system" | "developer") => {
                if let Content::Text(t) = content_of(m.get("content"), false)? {
                    if !t.is_empty() {
                        system.push(t);
                    }
                }
                continue;
            }
            Some("user") => ("user", content_of(m.get("content"), true)?),
            Some("assistant") => ("assistant", assistant_content(m)?),
            Some("tool") => ("user", tool_result(m)?),
            _ => {
                let shown = match role {
                    None => "undefined".to_string(),
                    Some(Value::Str(s)) => s.clone(),
                    Some(Value::Obj(_)) => "[object Object]".to_string(),
                    Some(v) => v.to_json(), // null, numbers, booleans read the same; arrays are rare enough
                };
                return Err(format!("Role \"{shown}\" không dùng được với Claude."));
            }
        };
        if content.is_empty() {
            continue;
        }
        match out.pop() {
            Some((s, before)) if s == side => out.push((side, before.join(content))),
            last => {
                out.extend(last);
                out.push((side, content));
            }
        }
    }
    if out.first().map(|(side, _)| *side) != Some("user") {
        return Err("Claude cần tin nhắn đầu là user.".into());
    }
    let limit = |k: &str| openai.get(k).map(Value::number).filter(|n| *n > 0.0);
    let max = limit("max_completion_tokens").or_else(|| limit("max_tokens")).unwrap_or(4000.0);
    let mut body = Value::obj()
        .with("model", Value::str(upstream_model))
        .with("max_tokens", num(max))
        .with("messages", Value::Arr(out.into_iter().map(|(r, c)| Value::obj().with("role", Value::str(r)).with("content", c.value())).collect()));
    if !system.is_empty() {
        body.set("system", Value::str(system.join("\n\n")));
    }
    if openai.get("stream").is_some_and(Value::is_true) {
        body.set("stream", Value::Bool(true));
    }
    match given(openai, "stop") {
        None => {}
        Some(Value::Str(s)) => body.set("stop_sequences", Value::strs(&[s])),
        Some(Value::Arr(list)) if list.iter().all(|s| s.as_str().is_some()) => {
            if !list.is_empty() {
                body.set("stop_sequences", Value::Arr(list.clone()));
            }
        }
        Some(_) => return Err("stop phải là chữ hoặc mảng chữ.".into()),
    }
    let tools = given(openai, "tools").map(tools_of).transpose()?.unwrap_or_default();
    let choice = tool_choice(openai, !tools.is_empty())?;
    if !tools.is_empty() {
        body.set("tools", Value::Arr(tools));
    }
    if let Some(c) = choice {
        body.set("tool_choice", c);
    }
    let mut output = Value::obj();
    match given(openai, "reasoning_effort") {
        None => {}
        // Thinking cannot be turned off on every Claude model; the least of it can be asked for on all of them.
        Some(Value::Str(s)) if s == "none" || s == "minimal" => output.set("effort", Value::str("low")),
        Some(Value::Str(s)) if ["low", "medium", "high", "xhigh", "max"].contains(&s.as_str()) => output.set("effort", Value::str(s)),
        Some(_) => return Err("reasoning_effort phải là none, minimal, low, medium, high, xhigh hoặc max.".into()),
    }
    if let Some(rf) = given(openai, "response_format") {
        match kind_of(rf) {
            Some("text") => {}
            Some("json_schema") => {
                let schema = rf.get("json_schema").and_then(|j| j.get("schema")).filter(|s| s.is_obj());
                let schema = schema.ok_or("response_format thiếu json_schema.schema.")?;
                output.set("format", typed("json_schema").with("schema", schema.clone()));
            }
            _ => return Err("Claude chỉ nhận response_format kiểu json_schema hoặc text.".into()),
        }
    }
    if matches!(&output, Value::Obj(o) if !o.is_empty()) {
        body.set("output_config", output);
    }
    Ok(body)
}

// ── Answer ───────────────────────────────────────────────────────────────────────────────────────────────

/// Claude's reason in OpenAI's words, and Claude's own word when OpenAI has none that says the same.
fn finish_of(stop_reason: Option<&str>) -> (&'static str, Option<&str>) {
    match stop_reason {
        None | Some("end_turn" | "stop_sequence") => ("stop", None),
        Some("max_tokens") => ("length", None),
        Some("tool_use") => ("tool_calls", None),
        Some("refusal") => ("content_filter", None),
        // Not the answer that was asked for: never "stop", which would pass for a whole one.
        Some(s @ ("model_context_window_exceeded" | "schema_enforcement_failed" | "server_timeout" | "pause_turn")) => ("length", Some(s)),
        other => ("stop", other),
    }
}

pub fn from_anthropic(reply: &Value, public_model: &str) -> Value {
    let empty = Vec::new();
    let blocks = reply.get("content").and_then(Value::as_arr).unwrap_or(&empty);
    let text: String = blocks.iter().filter(|b| kind_of(b) == Some("text")).map(|b| b.get("text").and_then(Value::as_str).unwrap_or("")).collect();
    let calls: Vec<Value> = blocks.iter().filter(|b| kind_of(b) == Some("tool_use") && b.has("name")).map(|b| {
        let input = b.get("input").map_or("{}".into(), Value::to_json);
        call(b, None, &input)
    }).collect();
    let mut message = Value::obj().with("role", Value::str("assistant"));
    message.set("content", if text.is_empty() && !calls.is_empty() { Value::Null } else { Value::str(text) });
    if !calls.is_empty() {
        message.set("tool_calls", Value::Arr(calls));
    }
    let id = reply.get("id").filter(|v| v.truthy()).cloned().unwrap_or_else(|| Value::str("chatcmpl-local"));
    let out = Value::obj()
        .with("id", id)
        .with("object", Value::str("chat.completion"))
        .with("model", Value::str(public_model))
        .with("choices", Value::Arr(vec![finished(Value::obj().with("index", Value::int(0)).with("message", message), reply.get("stop_reason"))]));
    match reply.get("usage") {
        Some(u) if u.is_obj() => out.with("usage", openai_usage(u)),
        _ => out,
    }
}

fn finished(choice: Value, stop_reason: Option<&Value>) -> Value {
    let (finish, own) = finish_of(stop_reason.and_then(Value::as_str));
    let choice = choice.with("finish_reason", Value::str(finish));
    match own {
        Some(word) => choice.with("native_finish_reason", Value::str(word)),
        None => choice,
    }
}

/// One OpenAI tool call from a `tool_use` block. `index`: its place, which only a stream has.
fn call(block: &Value, index: Option<usize>, arguments: &str) -> Value {
    let part = |k: &str| block.get(k).cloned().unwrap_or(Value::Null);
    let out = index.map_or_else(Value::obj, |i| Value::obj().with("index", Value::int(i as i64)));
    out.with("id", part("id"))
        .with("type", Value::str("function"))
        .with("function", Value::obj().with("name", part("name")).with("arguments", Value::str(arguments)))
}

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

/// Claude's stream turned into OpenAI's, as it arrives.
pub struct Stream {
    model: String,
    counting: bool,
    usage: Value,
    stop_reason: Option<Value>,
    calls: Vec<Call>,
    /// The end was sent, or an error in its place: nothing may follow.
    pub ended: bool,
    bytes: Vec<u8>, // a character split between two reads
    pending: String,
}

struct Call {
    block: f64,
    input: Value,
    begun: bool, // some of its arguments were sent
}

impl Stream {
    /// `counting`: the caller asked for the token counts.
    pub fn new(model: &str, counting: bool) -> Stream {
        Stream { model: model.into(), counting, usage: Value::obj(), stop_reason: None, calls: vec![], ended: false, bytes: vec![], pending: String::new() }
    }

    /// What to send on for the bytes that came in.
    pub fn feed(&mut self, bytes: &[u8]) -> String {
        self.bytes.extend_from_slice(bytes);
        // Only whole UTF-8 characters go into the text; a split one waits for its next bytes.
        let valid = match std::str::from_utf8(&self.bytes) {
            Ok(s) => s.len(),
            Err(e) => e.valid_up_to(),
        };
        self.pending.push_str(std::str::from_utf8(&self.bytes[..valid]).unwrap_or(""));
        self.bytes.drain(..valid);
        let (events, rest) = pull_sse(&self.pending);
        self.pending = rest;
        events.iter().map(|(event, data)| self.event(event, data)).collect()
    }

    /// The source closed. Without Claude's own end, the answer was cut, and the caller is told.
    pub fn close(&mut self) -> String {
        let last = self.feed(b"\n\n");
        last + &self.fail("Claude ngắt giữa chừng, câu trả lời chưa trọn.", "upstream_cut", None)
    }

    /// An error inside the stream, in the shape OpenAI's SDKs raise. No `[DONE]` follows.
    pub fn fail(&mut self, message: &str, kind: &str, code: Option<&Value>) -> String {
        if self.ended {
            return String::new();
        }
        self.ended = true;
        let mut error = Value::obj().with("message", Value::str(message)).with("type", Value::str(kind));
        if let Some(c) = code {
            error.set("code", c.clone());
        }
        let choice = Value::obj().with("index", Value::int(0)).with("delta", Value::obj().with("content", Value::str(""))).with("finish_reason", Value::str("error"));
        line(&self.chunk(vec![choice]).with("error", error))
    }

    pub fn event(&mut self, event: &str, data: &str) -> String {
        let Ok(v) = json::parse(data) else { return String::new() };
        if self.ended {
            return String::new();
        }
        let kind = kind_of(&v).unwrap_or(event);
        match kind {
            "ping" => ": ping\n\n".into(), // the caller sees that the line is alive during a long thought
            "message_start" | "message_delta" => {
                let top = v.get("message").unwrap_or(&v);
                if let (true, Some(Value::Obj(fields))) = (self.counting, top.get("usage")) {
                    for (k, n) in fields {
                        self.usage.set(k, n.clone()); // counts are totals: the later one replaces the earlier
                    }
                }
                if let Some(r) = v.get("delta").and_then(|d| given(d, "stop_reason")) {
                    self.stop_reason = Some(r.clone());
                }
                String::new()
            }
            "content_block_start" => match v.get("content_block") {
                Some(b) if kind_of(b) == Some("tool_use") => {
                    let start = call(b, Some(self.calls.len()), "");
                    self.calls.push(Call { block: block_index(&v), input: b.get("input").cloned().unwrap_or_else(Value::obj), begun: false });
                    self.delta("tool_calls", Value::Arr(vec![start]))
                }
                _ => String::new(),
            },
            "content_block_delta" => {
                let Some(d) = v.get("delta") else { return String::new() };
                let part = |k: &str| d.get(k).and_then(Value::as_str).filter(|t| !t.is_empty());
                match kind_of(d) {
                    Some("text_delta") => part("text").map_or(String::new(), |t| self.delta("content", Value::str(t))),
                    Some("input_json_delta") => part("partial_json").map_or(String::new(), |t| self.arguments(block_index(&v), Some(t))),
                    _ => String::new(),
                }
            }
            "content_block_stop" => self.arguments(block_index(&v), None),
            "message_stop" => {
                let mut out = String::new();
                if let Some(r) = self.stop_reason.take() {
                    let choice = Value::obj().with("index", Value::int(0)).with("delta", Value::obj());
                    out += &line(&self.chunk(vec![finished(choice, Some(&r))]));
                }
                if matches!(&self.usage, Value::Obj(o) if !o.is_empty()) {
                    out += &line(&self.chunk(vec![]).with("usage", openai_usage(&self.usage)));
                }
                self.ended = true;
                out + "data: [DONE]\n\n"
            }
            "error" => {
                let e = v.get("error");
                let message = e.and_then(|e| e.get("message")).and_then(Value::as_str).unwrap_or("Claude báo lỗi giữa chừng.").to_string();
                self.fail(&message, "upstream_error", e.and_then(|e| e.get("type")))
            }
            _ => String::new(),
        }
    }

    /// More of a call's arguments. `None`: the block is over; a tool without arguments then gets its `{}`.
    fn arguments(&mut self, block: f64, more: Option<&str>) -> String {
        let Some(i) = self.calls.iter().rposition(|c| c.block == block) else { return String::new() };
        let c = &mut self.calls[i];
        let text = match more {
            Some(t) => t.to_string(),
            None if c.begun => return String::new(),
            None => c.input.to_json(),
        };
        c.begun = true;
        self.delta("tool_calls", Value::Arr(vec![Value::obj()
            .with("index", Value::int(i as i64))
            .with("function", Value::obj().with("arguments", Value::str(text)))]))
    }
    fn delta(&self, key: &str, v: Value) -> String {
        line(&self.chunk(vec![Value::obj()
            .with("index", Value::int(0))
            .with("delta", Value::obj().with(key, v))
            .with("finish_reason", Value::Null)]))
    }
    fn chunk(&self, choices: Vec<Value>) -> Value {
        Value::obj()
            .with("id", Value::str("chatcmpl-local"))
            .with("object", Value::str("chat.completion.chunk"))
            .with("model", Value::str(&self.model))
            .with("choices", Value::Arr(choices))
    }
}

fn block_index(event: &Value) -> f64 {
    event.get("index").map_or(0.0, Value::number)
}
fn line(v: &Value) -> String {
    format!("data: {}\n\n", v.to_json())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn body(s: &str) -> Result<Value, String> {
        to_anthropic_body(&json::parse(s).unwrap(), "up")
    }
    /// The body for one "Hi" and these other fields, from after the messages.
    fn with(fields: &str) -> Result<String, String> {
        let b = body(&format!(r#"{{"messages":[{{"role":"user","content":"Hi"}}],{fields}}}"#))?.to_json();
        Ok(b.replacen(r#"{"model":"up","#, "", 1).replacen(r#""messages":[{"role":"user","content":"Hi"}]"#, "", 1).trim_end_matches('}').to_string())
    }

    #[test]
    fn claude_body() {
        let req = json::parse(r#"{"model":"claude-haiku-5-5","max_tokens":"200","stream":true,
            "messages":[{"role":"system","content":"Be brief."},{"role":"user","content":"Hi"},{"role":"user","content":[{"type":"text","text":"there"}]}],
            "response_format":{"type":"json_schema","json_schema":{"schema":{"type":"object"}}}}"#).unwrap();
        assert_eq!(
            to_anthropic_body(&req, "up").unwrap().to_json(),
            r#"{"model":"up","max_tokens":200,"messages":[{"role":"user","content":"Hi\nthere"}],"system":"Be brief.","stream":true,"output_config":{"format":{"type":"json_schema","schema":{"type":"object"}}}}"#
        );
        let bad = |s: &str| body(s).err().unwrap();
        assert_eq!(bad(r#"{}"#), "Thiếu messages.");
        assert_eq!(bad(r#"{"messages":[{"role":"tool","content":"x"}]}"#), "Tin nhắn role \"tool\" thiếu tool_call_id.");
        assert_eq!(bad(r#"{"messages":[{"content":"x"}]}"#), "Role \"undefined\" không dùng được với Claude.");
        assert_eq!(bad(r#"{"messages":[{"role":"assistant","content":"x"}]}"#), "Claude cần tin nhắn đầu là user.");
        assert_eq!(bad(r#"{"messages":[{"role":"user","content":[{"type":"input_audio"}]}]}"#), "Nội dung kiểu \"input_audio\" không dùng được ở đây với Claude, chỉ nhận chữ và ảnh.");
    }

    #[test]
    fn tools_calls_and_results() {
        let b = body(r#"{"messages":[
              {"role":"developer","content":"Use tools."},{"role":"user","content":"Weather?"},
              {"role":"assistant","content":null,"tool_calls":[
                {"id":"t1","type":"function","function":{"name":"w","arguments":"{\"c\":\"Huế\",\"n\":1.0}"}},
                {"id":"t2","type":"function","function":{"name":"now","arguments":""}}]},
              {"role":"tool","tool_call_id":"t1","content":"31"},{"role":"tool","tool_call_id":"t2","content":[{"type":"text","text":""}]},
              {"role":"user","content":"So?"}],
            "tools":[{"type":"function","function":{"name":"w","description":"d","strict":true,"parameters":{"type":"object","properties":{"c":{"type":"string"}}}}},
                     {"type":"function","function":{"name":"now"}}],
            "tool_choice":{"type":"function","function":{"name":"w"}},"parallel_tool_calls":false}"#).unwrap();
        assert_eq!(b.get("system").unwrap().as_str(), Some("Use tools."));
        assert_eq!(b.get("messages").unwrap().to_json(), concat!(r#"[{"role":"user","content":"Weather?"},"#,
            r#"{"role":"assistant","content":[{"type":"tool_use","id":"t1","name":"w","input":{"c":"Huế","n":1.0}},{"type":"tool_use","id":"t2","name":"now","input":{}}]},"#,
            r#"{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"31"},{"type":"tool_result","tool_use_id":"t2"},{"type":"text","text":"So?"}]}]"#));
        assert_eq!(b.get("tools").unwrap().to_json(), concat!(r#"[{"name":"w","description":"d","input_schema":{"type":"object","properties":{"c":{"type":"string"}}},"strict":true},"#,
            r#"{"name":"now","input_schema":{"type":"object","properties":{}}}]"#));
        assert_eq!(b.get("tool_choice").unwrap().to_json(), r#"{"type":"tool","name":"w","disable_parallel_tool_use":true}"#);

        let tools = r#""tools":[{"type":"function","function":{"name":"a","parameters":{}}}]"#;
        let choice = |c: &str| body(&format!(r#"{{"messages":[{{"role":"user","content":"x"}}],{tools},"tool_choice":{c}}}"#)).map(|b| b.get("tool_choice").unwrap().to_json());
        assert_eq!(choice("\"required\"").unwrap(), r#"{"type":"any"}"#);
        assert_eq!(choice("\"none\"").unwrap(), r#"{"type":"none"}"#);
        assert!(choice("\"maybe\"").is_err());
        assert!(with(r#""tool_choice":"required""#).is_err());
        assert_eq!(with(r#""tools":[],"tool_choice":"auto","parallel_tool_calls":false"#).unwrap(), r#""max_tokens":4000,"#);
        assert!(with(r#""tools":[{"type":"custom"}]"#).unwrap_err().contains("custom"));
        assert!(body(r#"{"messages":[{"role":"user","content":"x"},{"role":"assistant","tool_calls":[{"id":"a","function":{"name":"w","arguments":"{oops"}}]}]}"#).unwrap_err().contains("\"w\""));
    }

    #[test]
    fn images() {
        let user = |parts: &str| body(&format!(r#"{{"messages":[{{"role":"user","content":{parts}}}]}}"#)).map(|b| b.get("messages").unwrap().as_arr().unwrap()[0].get("content").unwrap().to_json());
        assert_eq!(user(r#"[{"type":"text","text":"See"},{"type":"image_url","image_url":{"url":"data:image/png;base64,AAA=","detail":"high"}},{"type":"image_url","image_url":{"url":"https://x.io/a.jpg"}},{"type":"text","text":"?"}]"#).unwrap(),
            concat!(r#"[{"type":"text","text":"See"},{"type":"image","source":{"type":"base64","media_type":"image/png","data":"AAA="}},"#,
                r#"{"type":"image","source":{"type":"url","url":"https://x.io/a.jpg"}},{"type":"text","text":"?"}]"#));
        for bad in [r#"[{"type":"image_url"}]"#, r#"[{"type":"image_url","image_url":{"url":"data:image/png,AAA"}}]"#, r#"[{"type":"image_url","image_url":{"url":"file:///etc/hosts"}}]"#] {
            assert!(user(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn other_fields() {
        assert_eq!(with(r#""max_tokens":5,"max_completion_tokens":9,"stop":"END""#).unwrap(), r#""max_tokens":9,,"stop_sequences":["END"]"#);
        assert_eq!(with(r#""stop":["a","b"],"reasoning_effort":"none""#).unwrap(), r#""max_tokens":4000,,"stop_sequences":["a","b"],"output_config":{"effort":"low""#);
        // Harmless, null or at its usual value: as if it were not there.
        assert_eq!(with(r#""user":"me","seed":7,"metadata":{"a":"b"},"temperature":1,"top_p":1.0,"n":1,"presence_penalty":0,"logprobs":false,"logit_bias":{},"top_k":null,"response_format":{"type":"text"}"#).unwrap(), r#""max_tokens":4000,"#);
        for bad in [r#""temperature":0.2"#, r#""n":2"#, r#""logprobs":true"#, r#""functions":[]"#, r#""whatever":1"#] {
            let name = bad.split('"').nth(1).unwrap();
            assert!(with(bad).unwrap_err().contains(name), "{bad}");
        }
        for bad in [r#""response_format":{"type":"json_object"}"#, r#""response_format":{"type":"json_schema"}"#, r#""stop":5"#, r#""reasoning_effort":"huge""#] {
            assert!(with(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn claude_reply_and_stream() {
        let r = json::parse(r#"{"id":"msg_1","content":[{"type":"text","text":"a"},{"type":"tool_use"},{"type":"text","text":"b"}],"stop_reason":"max_tokens"}"#).unwrap();
        assert_eq!(from_anthropic(&r, "pub").to_json(),
            r#"{"id":"msg_1","object":"chat.completion","model":"pub","choices":[{"index":0,"message":{"role":"assistant","content":"ab"},"finish_reason":"length"}]}"#);
        let r = json::parse(r#"{"content":[{"type":"tool_use","id":"t1","name":"w","input":{"c":"Huế"}}],"stop_reason":"tool_use"}"#).unwrap();
        assert_eq!(from_anthropic(&r, "pub").get("choices").unwrap().to_json(),
            r#"[{"index":0,"message":{"role":"assistant","content":null,"tool_calls":[{"id":"t1","type":"function","function":{"name":"w","arguments":"{\"c\":\"Huế\"}"}}]},"finish_reason":"tool_calls"}]"#);
        let r = json::parse(r#"{"content":[],"stop_reason":"schema_enforcement_failed"}"#).unwrap();
        assert!(from_anthropic(&r, "pub").to_json().contains(r#""finish_reason":"length","native_finish_reason":"schema_enforcement_failed""#));
        let r = json::parse(r#"{"content":[],"usage":{"input_tokens":10,"cache_read_input_tokens":5,"cache_creation_input_tokens":2,"output_tokens":3}}"#).unwrap();
        assert_eq!(from_anthropic(&r, "pub").get("usage").unwrap().to_json(),
            r#"{"prompt_tokens":17,"completion_tokens":3,"total_tokens":20,"prompt_tokens_details":{"cached_tokens":5}}"#);

        let mut s = Stream::new("m", true);
        assert_eq!(s.event("", r#"{"type":"message_start","message":{"usage":{"input_tokens":9,"output_tokens":1}}}"#), "");
        assert_eq!(s.event("", r#"{"type":"message_delta","usage":{"output_tokens":7}}"#), "");
        assert_eq!(s.event("message_stop", "{}"),
            "data: {\"id\":\"chatcmpl-local\",\"object\":\"chat.completion.chunk\",\"model\":\"m\",\"choices\":[],\"usage\":{\"prompt_tokens\":9,\"completion_tokens\":7,\"total_tokens\":16,\"prompt_tokens_details\":{\"cached_tokens\":0}}}\n\ndata: [DONE]\n\n");
        let (events, rest) = pull_sse("event: content_block_delta\r\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"Xin\"}}\r\n\r\n: ping\n\nevent: message_stop\ndata: {\"type\":\"message_stop\"}\n\npart");
        assert_eq!(rest, "part");
        assert_eq!(events.len(), 2);
        let mut s = Stream::new("m", false);
        assert_eq!(s.event(&events[0].0, &events[0].1),
            "data: {\"id\":\"chatcmpl-local\",\"object\":\"chat.completion.chunk\",\"model\":\"m\",\"choices\":[{\"index\":0,\"delta\":{\"content\":\"Xin\"},\"finish_reason\":null}]}\n\n");
        assert_eq!(s.event(&events[1].0, &events[1].1), "data: [DONE]\n\n");
        assert_eq!(s.close(), "", "nothing after the end");
    }

    #[test]
    fn a_stream_in_the_smallest_pieces() {
        let text = concat!("event: message_start\r\ndata: {\"type\":\"message_start\",\"message\":{}}\r\n\r\n",
            "event: content_block_delta\r\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Huế\"}}\r\n\r\n",
            "event: message_delta\ndata: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"end_turn\"}}\n\nevent: message_stop\ndata: {\"type\":\"message_stop\"}\n\n");
        let (mut whole, mut small) = (Stream::new("m", false), Stream::new("m", false));
        let all = whole.feed(text.as_bytes()) + &whole.close();
        let bit: String = text.as_bytes().iter().map(|b| small.feed(&[*b])).collect();
        assert_eq!(all, bit + &small.close());
        assert!(all.contains("Huế") && all.contains(r#""delta":{},"finish_reason":"stop""#) && all.ends_with("data: [DONE]\n\n"));
    }
}
