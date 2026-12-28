//! Requests to AI providers over HTTPS through `/usr/bin/curl`, which every Mac has: Rust's standard library has
//! no TLS. The key goes to curl in a config file on one pipe and the body on another: never on the command line (where
//! `ps` shows them) and never in a temporary file. `-q` first, so the user's ~/.curlrc cannot change anything.

use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::fd::OwnedFd;
use std::os::unix::net::UnixStream;
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::Duration;

pub struct Request<'a> {
    pub method: &'a str,
    pub url: &'a str,
    pub headers: Vec<(String, String)>,
    pub body: Option<Vec<u8>>,
    /// The longest the source may send nothing, before its answer and in the middle of it.
    pub silence: Duration,
    /// The longest the whole exchange may take. `None`: as long as something keeps coming.
    pub total: Option<Duration>,
}

pub enum Failure {
    Timeout,
    Unreachable,
    /// The caller went away while waiting.
    Gone,
}

/// Stops a request from another thread, whether or not its answer has begun.
#[derive(Clone, Default)]
pub struct Cancel(Arc<Mutex<Running>>);

#[derive(Default)]
struct Running {
    gone: bool,
    child: Option<Child>,
}

impl Cancel {
    pub fn cancel(&self) {
        let mut r = self.0.lock().unwrap();
        r.gone = true;
        if let Some(c) = &mut r.child {
            let _ = c.kill();
        }
    }
    pub fn is_cancelled(&self) -> bool {
        self.0.lock().unwrap().gone
    }
    /// curl's exit code. Only once its output has ended, so this does not keep the lock.
    fn exit_code(&self) -> Option<i32> {
        self.0.lock().unwrap().child.as_mut()?.wait().ok()?.code()
    }
    fn stop(&self) {
        if let Some(mut c) = self.0.lock().unwrap().child.take() {
            let _ = c.kill();
            let _ = c.wait();
        }
    }
}

/// An answer whose head has been read; the body is read from `body` as it arrives.
pub struct Response {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub body: BufReader<UnixStream>,
    running: Cancel,
}

impl Response {
    pub fn ok(&self) -> bool {
        (200..300).contains(&self.status)
    }
    pub fn header(&self, name: &str) -> &str {
        self.headers.iter().find(|(k, _)| k.eq_ignore_ascii_case(name)).map_or("", |(_, v)| v)
    }
    pub fn is_stream(&self) -> bool {
        self.header("content-type").contains("text/event-stream")
    }
    /// The next bytes, 0 at the end of a whole answer. `TimedOut`: the source went silent. `UnexpectedEof`: the
    /// connection broke, so a cut answer is never taken for a whole one.
    pub fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        match self.body.read(buf) {
            Ok(0) => match self.running.exit_code() {
                Some(0) => Ok(0),
                Some(28) => Err(io::ErrorKind::TimedOut.into()),
                _ => Err(io::Error::new(io::ErrorKind::UnexpectedEof, "the provider's answer was cut")),
            },
            Err(e) if silent(&e) => Err(io::ErrorKind::TimedOut.into()),
            other => other,
        }
    }
    pub fn read_all(&mut self) -> io::Result<Vec<u8>> {
        let mut out = Vec::new();
        let mut buf = [0u8; 16 * 1024];
        loop {
            match self.read(&mut buf)? {
                0 => return Ok(out),
                n => out.extend_from_slice(&buf[..n]),
            }
        }
    }
}

impl Drop for Response {
    fn drop(&mut self) {
        // The client went away or the answer is done: stop curl either way.
        self.running.stop();
    }
}

fn silent(e: &io::Error) -> bool {
    matches!(e.kind(), io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut)
}

/// A string as curl's config syntax wants it: double quotes, backslash escapes.
fn config_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// Everything but the body, which goes in on its own: curl takes at most 10 MB for a line of its config.
pub fn config(req: &Request) -> String {
    let mut cfg = format!("url = {}\nrequest = {}\n", config_str(req.url), config_str(req.method));
    for (k, v) in &req.headers {
        if k.contains(['\n', '\r', ':']) || v.contains(['\n', '\r']) {
            continue; // a header that could smuggle another line is dropped
        }
        cfg.push_str(&format!("header = {}\n", config_str(&format!("{k}: {v}"))));
    }
    if let Some(t) = req.total {
        cfg.push_str(&format!("max-time = {}\n", t.as_secs().max(1)));
    }
    if req.body.is_some() {
        cfg.push_str("data-binary = \"@-\"\n");
    }
    cfg
}

/// Making a pipe and marking it "not for children" are two steps on macOS. A curl started by another thread in between
/// would hold the pipe open, so they start one at a time.
static STARTING: Mutex<()> = Mutex::new(());

/// Sends the request and waits for the head of the answer. The body is let go as soon as curl has it.
pub fn send(mut req: Request, cancel: &Cancel) -> Result<Response, Failure> {
    let failed = |_| Failure::Unreachable;
    let body = req.body.take();
    let mut cfg = config(&Request { body: body.as_ref().map(|_| Vec::new()), ..req });
    // Should this server die, nobody is left to notice the silence: curl then gives up by itself.
    cfg.push_str(&format!("speed-limit = 1\nspeed-time = {}\n", req.silence.as_secs() + 60));

    let (answer, mut settings, mut stdin) = {
        let _one = STARTING.lock().unwrap_or_else(|e| e.into_inner());
        // Sockets instead of plain pipes: a socket can wait with a time limit.
        let (answer, curl_out) = UnixStream::pair().map_err(failed)?;
        let (settings, curl_cfg) = UnixStream::pair().map_err(failed)?;
        let mut cmd = Command::new("/usr/bin/curl");
        cmd.args(["-q", "-s", "-i", "-g", "--no-buffer", "--http1.1", "-H", "Expect:", "--connect-timeout", "15"])
            .args(["-K", "/dev/fd/2"]) // with -s curl writes nothing there, which leaves it free for the settings
            .stdin(if body.is_some() { Stdio::piped() } else { Stdio::null() })
            .stdout(Stdio::from(OwnedFd::from(curl_out)))
            .stderr(Stdio::from(OwnedFd::from(curl_cfg)));
        let mut child = cmd.spawn().map_err(failed)?;
        let stdin = child.stdin.take();
        let mut running = cancel.0.lock().unwrap();
        if running.gone {
            let _ = child.kill();
        }
        running.child = Some(child);
        (answer, settings, stdin)
    }; // `cmd` is gone here, and with it this side's copies of curl's ends
    let give_up = |f| {
        cancel.stop();
        Err(if cancel.is_cancelled() { Failure::Gone } else { f })
    };
    if settings.write_all(cfg.as_bytes()).is_err() {
        return give_up(Failure::Unreachable);
    }
    drop(settings);
    if let (Some(pipe), Some(b)) = (&mut stdin, &body) {
        if pipe.write_all(b).is_err() {
            return give_up(Failure::Unreachable);
        }
    }
    drop(stdin); // closed: curl starts
    drop(body);

    let _ = answer.set_read_timeout(Some(req.silence));
    let mut body = BufReader::new(answer);
    match read_head(&mut body) {
        Ok(Some((status, headers))) => Ok(Response { status, headers, body, running: cancel.clone() }),
        // No head: curl gave up. Its exit code tells a time-out (28) from the rest.
        Ok(None) => {
            let late = cancel.exit_code() == Some(28);
            give_up(if late { Failure::Timeout } else { Failure::Unreachable })
        }
        Err(e) => give_up(if silent(&e) { Failure::Timeout } else { Failure::Unreachable }),
    }
}

type Heads = (u16, Vec<(String, String)>);

/// Reads response heads until the final one (skipping `100 Continue`) and returns its status and headers.
/// `None` when the output ends or makes no sense before that.
fn read_head(r: &mut impl BufRead) -> io::Result<Option<Heads>> {
    loop {
        let mut line = Vec::new();
        r.read_until(b'\n', &mut line)?;
        let first = String::from_utf8_lossy(&line).into_owned();
        let Some(status) = first.split_whitespace().nth(1).and_then(|s| s.parse::<u16>().ok()) else { return Ok(None) };
        let mut headers = Vec::new();
        loop {
            line.clear();
            if r.read_until(b'\n', &mut line)? == 0 {
                return Ok(None);
            }
            let h = String::from_utf8_lossy(&line);
            let h = h.trim_end();
            if h.is_empty() {
                break;
            }
            if let Some((k, v)) = h.split_once(':') {
                headers.push((k.trim().to_string(), v.trim().to_string()));
            }
        }
        if !(100..200).contains(&status) {
            return Ok(Some((status, headers)));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn config_escapes_and_drops_bad_headers() {
        let req = Request {
            method: "POST",
            url: "https://x.io/v1/chat",
            headers: vec![("authorization".into(), "Bearer k\"1".into()), ("x-bad".into(), "a\nurl = evil".into())],
            body: Some("{\"a\":\"b\\nc\"}".into()),
            silence: Duration::from_secs(5),
            total: Some(Duration::from_millis(4000)),
        };
        assert_eq!(
            config(&req),
            "url = \"https://x.io/v1/chat\"\nrequest = \"POST\"\nheader = \"authorization: Bearer k\\\"1\"\nmax-time = 4\ndata-binary = \"@-\"\n"
        );
    }

    #[test]
    fn head_skips_continue() {
        let mut r: &[u8] = b"HTTP/1.1 100 Continue\r\n\r\nHTTP/2 429 \r\ncontent-type: application/json\r\nx: y\r\n\r\nbody";
        let headers = vec![("content-type".to_string(), "application/json".to_string()), ("x".into(), "y".into())];
        assert_eq!(read_head(&mut r).unwrap(), Some((429, headers)));
        assert_eq!(r, b"body");
    }
}
