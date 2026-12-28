//! The AI port from outside, over real sockets and the real curl, in front of a made-up source.
//! Time limits are short here; the real ones are in `Ai::new`.

use super::*;
use std::io::Write;
use std::net::TcpListener;
use std::sync::mpsc::{channel, Receiver, Sender};
use std::time::Duration as D;

const SSE: &str = "HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\nconnection: close\r\n";

struct Seen {
    head: Head,
    body: String,
}
impl Seen {
    fn json(&self) -> Value {
        json::parse(&self.body).unwrap()
    }
}

/// A source that hands every request to `answer`; what it was asked comes out of the receiver.
fn source(answer: impl Fn(&Seen, &mut TcpStream) + Send + Sync + 'static) -> (String, Receiver<Seen>) {
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let at = format!("http://{}", l.local_addr().unwrap());
    let (tx, rx) = channel();
    let answer = Arc::new(answer);
    std::thread::spawn(move || {
        for c in l.incoming() {
            let (mut c, answer, tx): (_, _, Sender<Seen>) = (c.unwrap(), answer.clone(), tx.clone());
            std::thread::spawn(move || {
                let (head, early) = http::read_head(&mut c).unwrap().unwrap();
                let body = http::read_body(&mut c, &head, &early, usize::MAX).ok().unwrap();
                let seen = Seen { head, body: String::from_utf8(body).unwrap() };
                answer(&seen, &mut c);
                let _ = tx.send(seen);
            });
        }
    });
    (at, rx)
}

/// The port, with Claude, Groq (key "sk-port") and Ollama all at `base`. Its number.
fn port(base: &str, change: impl Fn(&mut Ai)) -> u16 {
    static N: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let file = std::env::temp_dir().join(format!("now-port-test-{}-{}.json", std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
    std::fs::write(&file, format!(r#"{{"providers":[{{"id":"claude","baseUrl":"{base}","models":[{{"id":"claude-haiku-5-5"}},{{"id":"pet","upstream":"claude-opus-5-6"}}]}},
        {{"id":"groq","baseUrl":"{base}/v1"}},{{"id":"local","baseUrl":"{base}/v1"}}]}}"#)).unwrap();
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let at = l.local_addr().unwrap().port();
    let mut ai = Ai::new(at);
    ai.file = Box::new(move || file.clone());
    ai.env = Box::new(|_| Some("sk-port".into()));
    change(&mut ai);
    let ai = Arc::new(ai);
    std::thread::spawn(move || {
        for c in l.incoming() {
            let (mut c, ai) = (c.unwrap(), ai.clone());
            std::thread::spawn(move || {
                let (head, early) = http::read_head(&mut c).unwrap().unwrap();
                let _ = ai.handle(&head, &early, &mut c);
            });
        }
    });
    at
}

fn open(port: u16, path: &str, headers: &str, body: &str) -> TcpStream {
    let mut s = TcpStream::connect(("127.0.0.1", port)).unwrap();
    s.set_read_timeout(Some(D::from_secs(20))).unwrap();
    write!(s, "POST {path} HTTP/1.1\r\nHost: x\r\n{headers}Content-Length: {}\r\n\r\n", body.len()).unwrap();
    s.write_all(body.as_bytes()).unwrap();
    s
}

struct Reply {
    status: u16,
    head: String,
    body: String,
    /// The answer came to its proper end, and was not just disconnected.
    whole: bool,
}
impl Reply {
    fn error(&self) -> Value {
        json::parse(&self.body).unwrap().get("error").unwrap().clone()
    }
    /// The JSON of every `data:` line but `[DONE]`.
    fn data(&self) -> Vec<Value> {
        self.body.lines().filter_map(|l| l.strip_prefix("data: ")).filter(|d| *d != "[DONE]").map(|d| json::parse(d).unwrap()).collect()
    }
}

fn finish(mut s: TcpStream) -> Reply {
    let mut all = Vec::new();
    let _ = s.read_to_end(&mut all);
    let cut = all.windows(4).position(|w| w == b"\r\n\r\n").expect("no answer") + 4;
    let head = String::from_utf8(all[..cut].to_vec()).unwrap();
    let status = head.split(' ').nth(1).unwrap().parse().unwrap();
    let (mut rest, mut body, mut whole) = (&all[cut..], Vec::new(), true);
    if head.contains("Transfer-Encoding: chunked") {
        loop {
            let Some(i) = rest.windows(2).position(|w| w == b"\r\n") else { whole = false; break };
            let n = usize::from_str_radix(std::str::from_utf8(&rest[..i]).unwrap(), 16).unwrap();
            if n == 0 { break }
            body.extend_from_slice(&rest[i + 2..i + 2 + n]);
            rest = &rest[i + 4 + n..];
        }
    } else {
        body = rest.to_vec();
    }
    Reply { status, head, body: String::from_utf8(body).unwrap(), whole }
}
fn post(port: u16, path: &str, body: &str) -> Reply {
    finish(open(port, path, "", body))
}
fn say(c: &mut TcpStream, text: &str) {
    let _ = c.write_all(text.as_bytes());
}
fn reply(c: &mut TcpStream, status: &str, headers: &str, body: &str) {
    say(c, &format!("HTTP/1.1 {status}\r\ncontent-type: application/json\r\n{headers}content-length: {}\r\nconnection: close\r\n\r\n{body}", body.len()));
}
fn ev(data: &str) -> String {
    let v = json::parse(data).unwrap();
    format!("event: {}\ndata: {data}\n\n", v.get("type").unwrap().as_str().unwrap())
}
const HI: &str = r#""messages":[{"role":"user","content":"hi"}]"#;
fn hi(model: &str, stream: bool) -> String {
    format!(r#"{{"model":"{model}","stream":{stream},"max_tokens":50,{HI}}}"#)
}
const CHAT: &str = "/v1/chat/completions";

// 1 and 2: Claude through the OpenAI door

#[test]
fn claude_stream_with_a_tool_call_and_the_real_stop_reason() {
    let (at, seen) = source(|_, c| {
        say(c, &format!("{SSE}request-id: req_7\r\n\r\n"));
        for e in [
            r#"{"type":"message_start","message":{"usage":{"input_tokens":9,"output_tokens":1}}}"#,
            r#"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}"#,
            r#"{"type":"ping"}"#,
            r#"{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hmm"}}"#,
            r#"{"type":"content_block_stop","index":0}"#,
            r#"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Để xem"}}"#,
            r#"{"type":"content_block_start","index":2,"content_block":{"type":"tool_use","id":"t1","name":"w","input":{}}}"#,
            r#"{"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":""}}"#,
            r#"{"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"{\"c\":"}}"#,
            r#"{"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"\"Huế\"}"}}"#,
            r#"{"type":"content_block_stop","index":2}"#,
            r#"{"type":"content_block_start","index":3,"content_block":{"type":"tool_use","id":"t2","name":"now","input":{}}}"#,
            r#"{"type":"content_block_stop","index":3}"#,
            r#"{"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":7}}"#,
            r#"{"type":"message_stop"}"#,
        ] {
            say(c, &ev(e));
        }
    });
    let p = port(&at, |_| {});
    let r = post(p, CHAT, &format!(r#"{{"model":"pet","stream":true,"stream_options":{{"include_usage":true}},{HI},"tools":[{{"type":"function","function":{{"name":"w"}}}}]}}"#));
    assert!(r.whole && r.body.ends_with("data: [DONE]\n\n") && r.body.contains(": ping\n\n") && !r.body.contains("hmm"));
    assert!(r.head.contains("x-request-id: req_7"), "{}", r.head);
    let d = r.data();
    let (mut text, mut args, mut names) = (String::new(), [String::new(), String::new()], vec![]);
    for c in d.iter().filter_map(|v| v.get("choices")?.as_arr()?.first()) {
        let delta = c.get("delta").unwrap();
        text += delta.get("content").and_then(Value::as_str).unwrap_or("");
        for t in delta.get("tool_calls").and_then(Value::as_arr).unwrap_or(&vec![]) {
            let f = t.get("function").unwrap();
            args[t.get("index").unwrap().number() as usize] += f.get("arguments").unwrap().as_str().unwrap();
            names.extend(f.get("name").and_then(Value::as_str).map(String::from));
        }
    }
    assert_eq!((text.as_str(), args), ("Để xem", [r#"{"c":"Huế"}"#.to_string(), "{}".to_string()]));
    assert_eq!(names, ["w", "now"]);
    assert!(d[d.len() - 2].to_json().contains(r#""finish_reason":"tool_calls""#));
    assert!(d[d.len() - 1].to_json().contains(r#""total_tokens":16"#));
    let asked = seen.recv().unwrap();
    assert_eq!(asked.json().get("model").unwrap().as_str(), Some("claude-opus-5-6"));
    assert_eq!(asked.head.header("x-api-key"), Some("sk-port"));
}

#[test]
fn claude_error_or_early_end_in_a_stream_is_visible() {
    let text = ev(r#"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"half"}}"#);
    let error = ev(r#"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#);
    let whole = ev(r#"{"type":"message_delta","delta":{"stop_reason":"max_tokens"}}"#) + &ev(r#"{"type":"message_stop"}"#);
    // A promised length that never comes is what a broken connection looks like.
    for (headers, tail, kind) in [("", error.clone(), "upstream_error"), ("", String::new(), "upstream_cut"), ("content-length: 9999\r\n", String::new(), "upstream_cut"), ("", error + &whole, "upstream_error")] {
        let text = text.clone();
        let (at, _seen) = source(move |_, c| say(c, &format!("{SSE}{headers}\r\n{text}{tail}")));
        let r = post(port(&at, |_| {}), CHAT, &hi("claude-haiku-5-5", true));
        assert!(!r.body.contains("[DONE]") && r.body.contains("half"), "{}", r.body);
        let last = r.data().pop().unwrap();
        assert_eq!(last.get("error").unwrap().get("type").unwrap().as_str(), Some(kind));
        assert!(last.to_json().contains(r#""finish_reason":"error""#));
        if kind == "upstream_error" {
            assert!(last.to_json().contains(r#""message":"Overloaded","type":"upstream_error","code":"overloaded_error""#));
        }
    }
    let (at, _seen) = source(move |_, c| say(c, &format!("{SSE}\r\n{text}{whole}")));
    let r = post(port(&at, |_| {}), CHAT, &hi("claude-haiku-5-5", true));
    assert!(r.body.contains(r#""finish_reason":"length""#) && r.body.ends_with("[DONE]\n\n"));
}

#[test]
fn claude_in_one_piece_with_tools_and_an_image() {
    let (at, seen) = source(|_, c| reply(c, "200 OK", "request-id: req_1\r\nanthropic-ratelimit-requests-remaining: 4\r\n",
        r#"{"id":"msg_1","content":[{"type":"thinking","thinking":"x"},{"type":"tool_use","id":"t1","name":"w","input":{"c":1}}],"stop_reason":"tool_use"}"#));
    let p = port(&at, |_| {});
    let r = post(p, CHAT, r#"{"model":"claude-haiku-5-5","max_completion_tokens":70,"tools":[{"type":"function","function":{"name":"w"}}],
        "messages":[{"role":"user","content":[{"type":"text","text":"?"},{"type":"image_url","image_url":{"url":"data:image/png;base64,AAA="}}]}]}"#);
    assert_eq!(r.status, 200);
    assert!(r.body.contains(r#""content":null,"tool_calls":[{"id":"t1","type":"function","function":{"name":"w","arguments":"{\"c\":1}"}}]},"finish_reason":"tool_calls""#), "{}", r.body);
    assert!(r.head.contains("anthropic-ratelimit-requests-remaining: 4") && r.head.contains("x-request-id: req_1"));
    let asked = seen.recv().unwrap().body;
    assert!(asked.contains(r#""max_tokens":70"#) && asked.contains(r#""media_type":"image/png","data":"AAA=""#), "{asked}");

    let r = post(p, CHAT, &format!(r#"{{"model":"claude-haiku-5-5","temperature":0.2,{HI}}}"#));
    assert_eq!(r.status, 400);
    assert!(r.error().get("message").unwrap().as_str().unwrap().contains("temperature"));
    assert!(seen.try_recv().is_err(), "a refused request reached the source");
}

// 3: silence, not length

#[test]
fn an_answer_may_take_long_but_not_be_silent() {
    let short = |ai: &mut Ai| ai.patience = Patience { stream: D::from_millis(400), whole: D::from_millis(900) };
    // Four times the limit in all, never more than a quarter of it in silence.
    let (at, _seen) = source(|_, c| {
        say(c, &format!("{SSE}\r\n"));
        for i in 0..16 {
            std::thread::sleep(D::from_millis(100));
            say(c, &format!("data: {{\"n\":{i}}}\n\n"));
        }
    });
    let r = post(port(&at, short), CHAT, &hi("local/m", true));
    assert!(r.whole && r.data().len() == 16, "{}", r.body);

    // Silent after the first words: every style says so in its own way, and none looks complete.
    let (at, _seen) = source(|_, c| {
        say(c, &format!("{SSE}\r\n{}", ev(r#"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"A"}}"#)));
        std::thread::sleep(D::from_secs(3));
    });
    let p = port(&at, short);
    let r = post(p, CHAT, &hi("claude-haiku-5-5", true));
    assert!(r.data().pop().unwrap().to_json().contains(r#""type":"timeout""#) && !r.body.contains("[DONE]"));
    let r = post(p, "/v1/messages", &hi("claude-haiku-5-5", true));
    assert!(!r.whole && r.body.ends_with("event: error\ndata: {\"type\":\"error\",\"error\":{\"type\":\"timeout_error\",\"message\":\"Claude không trả lời kịp.\"}}\n\n"), "{}", r.body);
    let r = post(p, CHAT, &hi("local/m", true));
    assert!(!r.whole && r.data().pop().unwrap().get("error").is_some());

    // Silent from the start: 504. An answer in one piece gets longer than a stream.
    let (at, _seen) = source(|s, c| {
        std::thread::sleep(D::from_millis(if s.body.contains("never") { 3000 } else { 600 }));
        reply(c, "200 OK", "", "{}");
    });
    let p = port(&at, short);
    assert_eq!(post(p, CHAT, &hi("local/m", true)).status, 504);
    assert_eq!(post(p, CHAT, &hi("local/m", false)).status, 200);
    let r = post(p, "/v1/messages", &hi("claude-haiku-5-5", false).replace("hi", "never"));
    assert_eq!((r.status, r.error().get("type").unwrap().as_str()), (504, Some("timeout_error")));
}

#[test]
fn an_answer_cut_by_the_source_is_not_passed_off_as_whole() {
    let (at, _seen) = source(|s, c| {
        let kind = if s.json().get("stream").unwrap().is_true() { "text/event-stream" } else { "application/json" };
        say(c, &format!("HTTP/1.1 200 OK\r\ncontent-type: {kind}\r\ncontent-length: 999\r\n\r\ndata: {{}}\n\n"));
    });
    let p = port(&at, |_| {});
    let r = post(p, CHAT, &hi("local/m", true));
    assert!(!r.whole && r.body == "data: {}\n\n");
    assert_eq!(post(p, CHAT, &hi("local/m", false)).status, 502);
}

// 4: size

#[test]
fn large_bodies_and_a_readable_413() {
    let (at, seen) = source(|_, c| reply(c, "200 OK", "", "{}"));
    // Over curl's 10 MB for a config line, and with every kind of character that could be changed on the way.
    let filler = "a\\\"\\\\é@%\\n".repeat(1_300_000);
    let body = format!(r#"{{ "x": 1.0, "model":"local/m",  "messages":[{{"role":"user","content":"{filler}"}}]}}"#);
    let p = port(&at, |_| {});
    assert_eq!(post(p, CHAT, &body).status, 200);
    assert!(seen.recv().unwrap().body == body.replace("local/m", "m"), "the body was changed on the way");

    let p = port(&at, |ai| ai.body_limit = 2_000_000);
    for path in [CHAT, "/v1/messages"] {
        let r = post(p, path, &body);
        assert_eq!(r.status, 413);
        assert!(r.error().get("message").unwrap().as_str().unwrap().contains("2 MB"));
        assert_eq!(r.error().get("type").unwrap().as_str(), Some(if path == CHAT { "proxy_error" } else { "request_too_large" }));
    }
    let mut s = TcpStream::connect(("127.0.0.1", p)).unwrap();
    write!(s, "POST {CHAT} HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n").unwrap();
    for _ in 0..60 {
        write!(s, "{:x}\r\n{}\r\n", 100_000, "x".repeat(100_000)).unwrap();
    }
    write!(s, "0\r\n\r\n").unwrap();
    assert_eq!(finish(s).status, 413);
    assert!(seen.try_recv().is_err());
}

// 5: headers

#[test]
fn headers_that_help_the_caller_come_along() {
    let (at, seen) = source(|_, c| reply(c, "429 Too Many Requests",
        "Retry-After: 7\r\nx-should-retry: true\r\nx-ratelimit-remaining-tokens: 0\r\nanthropic-ratelimit-tokens-reset: soon\r\nrequest-id: req_9\r\nset-cookie: a=b\r\n",
        r#"{"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}"#));
    let p = port(&at, |_| {});
    for (path, model) in [(CHAT, "claude-haiku-5-5"), (CHAT, "openai/gpt-oss-20b"), (CHAT, "local/m"), ("/v1/messages", "claude-haiku-5-5"), ("/v1/embeddings", "local/m")] {
        let r = post(p, path, &hi(model, true));
        assert_eq!(r.status, 429);
        for h in ["Retry-After: 7\r\n", "x-should-retry: true\r\n", "x-ratelimit-remaining-tokens: 0\r\n", "anthropic-ratelimit-tokens-reset: soon\r\n", "request-id: req_9\r\n"] {
            assert!(r.head.contains(h), "{model} {h}");
        }
        assert!(!r.head.contains("cookie") && r.body.contains("slow down"));
        seen.recv().unwrap();
        assert!(seen.try_recv().is_err(), "the port tried again by itself");
    }
}

// 6: the caller goes away

#[test]
fn a_caller_that_leaves_stops_the_source() {
    let (gone, left) = channel();
    let gone = Mutex::new(gone);
    let (at, _seen) = source(move |s, c| {
        if s.body.contains("begin") {
            say(c, &format!("{SSE}\r\ndata: {{}}\n\n"));
        }
        gone.lock().unwrap().send("asked").unwrap();
        let _ = c.read(&mut [0u8; 16]); // ends when the port hangs up
        gone.lock().unwrap().send("left").unwrap();
    });
    let p = port(&at, |_| {});
    for (path, model, words) in [(CHAT, "local/m", "wait"), (CHAT, "local/m", "begin"), (CHAT, "claude-haiku-5-5", "wait"), ("/v1/messages", "claude-haiku-5-5", "wait")] {
        for stream in [true, false] {
            let s = open(p, path, "", &hi(model, stream).replace("hi", words));
            assert_eq!(left.recv_timeout(D::from_secs(5)), Ok("asked"));
            std::thread::sleep(D::from_millis(50));
            let t0 = Instant::now();
            drop(s);
            assert_eq!(left.recv_timeout(D::from_secs(5)), Ok("left"), "{path} {words}");
            assert!(t0.elapsed() < D::from_millis(500), "{:?}", t0.elapsed());
        }
    }
}

// 7: Claude's own door, and embeddings

#[test]
fn messages_pass_through_unchanged() {
    let answer = [r#"{"type":"message_start","message":{"model":"claude-opus-5-6"}}"#, r#"{"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"Eq=="}}"#, r#"{"type":"message_stop"}"#].map(ev).concat();
    let sent = answer.clone();
    let (at, seen) = source(move |s, c| {
        if s.json().get("stream").is_some() { say(c, &format!("{SSE}request-id: req_2\r\n\r\n{sent}")) } else { reply(c, "200 OK", "", r#"{"input_tokens": 12}"#) }
    });
    let p = port(&at, |_| {});
    let theirs = "x-api-key: sk-caller\r\nAuthorization: Bearer sk-caller\r\nCookie: c=1\r\nanthropic-version: 2023-06-01\r\nanthropic-beta: one-1\r\nAnthropic-Beta: two-2\r\n";
    let body = r#"{"max_tokens":9, "model" : "pet","stream":true,"thinking":{"type":"adaptive"},"system":[{"type":"text","text":"model","cache_control":{"type":"ephemeral"}}],"tools":[{"name":"model","input_schema":{"model":"pet"}}],"n":1.0e2}"#;
    let r = finish(open(p, "/v1/messages?beta=true&x=1", theirs, body));
    assert!(r.whole && r.status == 200 && r.body == answer && r.head.contains("request-id: req_2"));
    let asked = seen.recv().unwrap();
    assert_eq!(asked.body, body.replacen("\"pet\"", "\"claude-opus-5-6\"", 1));
    assert_eq!(asked.head.target, "/v1/messages?beta=true");
    assert_eq!((asked.head.header("x-api-key"), asked.head.header("anthropic-version")), (Some("sk-port"), Some("2023-06-01")));
    let betas: Vec<_> = asked.head.headers.iter().filter(|(k, _)| k.eq_ignore_ascii_case("anthropic-beta")).map(|(_, v)| v.as_str()).collect();
    assert_eq!(betas, ["one-1", "two-2"]);
    assert!(!format!("{:?}", asked.head).contains("sk-caller") && asked.head.header("cookie").is_none());

    let r = post(p, "/v1/messages/count_tokens", &format!(r#"{{"model":"pet",{HI}}}"#));
    assert_eq!((r.status, r.body.as_str()), (200, r#"{"input_tokens": 12}"#));
    let asked = seen.recv().unwrap();
    assert_eq!((asked.head.path(), asked.head.header("anthropic-version")), ("/v1/messages/count_tokens", Some(catalog::ANTHROPIC_VERSION)));

    // What cannot be done is told in Claude's own shape, which its SDKs read.
    for (path, model, status, kind) in [("/v1/messages", "local/m", 400, "invalid_request_error"), ("/v1/messages", "nope", 404, "not_found_error"), ("/v1/messages/batches", "pet", 404, "not_found_error")] {
        let r = post(p, path, &hi(model, false));
        assert_eq!((r.status, r.error().get("type").unwrap().as_str()), (status, Some(kind)), "{path} {model}");
        assert!(r.body.starts_with(r#"{"type":"error","#));
    }
    let p = port(&at, |ai| ai.env = Box::new(|_| None));
    assert_eq!(post(p, "/v1/messages", &hi("pet", false)).error().get("type").unwrap().as_str(), Some("authentication_error"));
    assert!(seen.try_recv().is_err());
}

#[test]
fn embeddings_pass_through() {
    let (at, seen) = source(|_, c| reply(c, "200 OK", "", r#"{"data":[{"embedding":[0.10]}]}"#));
    let p = port(&at, |_| {});
    let r = post(p, "/v1/embeddings", r#"{"model":"local/bge","input":["a"]}"#);
    assert_eq!((r.status, r.body.as_str()), (200, r#"{"data":[{"embedding":[0.10]}]}"#));
    let asked = seen.recv().unwrap();
    assert_eq!((asked.head.path(), asked.body.as_str()), ("/v1/embeddings", r#"{"model":"bge","input":["a"]}"#));
    assert_eq!(post(p, "/v1/embeddings", r#"{"model":"pet","input":"a"}"#).status, 400);
}

#[test]
fn a_dead_source_is_a_502() {
    let at = format!("http://{}", TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap());
    let p = port(&at, |_| {});
    assert_eq!(post(p, CHAT, &hi("local/m", true)).status, 502);
    assert_eq!(post(p, "/v1/messages", &hi("pet", true)).error().get("type").unwrap().as_str(), Some("api_error"));
}
