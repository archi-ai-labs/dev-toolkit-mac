//! Requests to AI providers over HTTPS through `/usr/bin/curl`, which every Mac has: Rust's standard library has
//! no TLS. The key and the body go to curl on stdin as a config file, never on the command line (where `ps` shows
//! them) and never in a temporary file. `-q` first, so the user's ~/.curlrc cannot change anything.

use std::io::{self, BufRead, BufReader, Read, Write};
use std::process::{Child, ChildStdout, Command, Stdio};
use std::time::Duration;

pub struct Request<'a> {
    pub method: &'a str,
    pub url: &'a str,
    pub headers: Vec<(String, String)>,
    pub body: Option<String>,
    pub timeout: Duration,
}

pub enum Failure {
    Timeout,
    Unreachable,
}

/// An answer whose head has been read; the body is read from `body` as it arrives.
pub struct Response {
    pub status: u16,
    pub content_type: String,
    pub body: BufReader<ChildStdout>,
    child: Child,
}

impl Response {
    pub fn ok(&self) -> bool {
        (200..300).contains(&self.status)
    }
    /// The whole body; an error when curl did not end well (time-out or cut connection), so a cut answer is never
    /// taken for a whole one.
    pub fn read_all(&mut self) -> io::Result<Vec<u8>> {
        let mut out = Vec::new();
        self.body.read_to_end(&mut out)?;
        self.ended_well()?;
        Ok(out)
    }
    /// Call once the body has been read to its end.
    pub fn ended_well(&mut self) -> io::Result<()> {
        match self.child.wait()?.code() {
            Some(0) => Ok(()),
            _ => Err(io::Error::new(io::ErrorKind::UnexpectedEof, "the provider's answer was cut")),
        }
    }
}

impl Drop for Response {
    fn drop(&mut self) {
        // The client went away or the answer is done: stop curl either way.
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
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

pub fn config(req: &Request) -> String {
    let mut cfg = format!("url = {}\nrequest = {}\n", config_str(req.url), config_str(req.method));
    for (k, v) in &req.headers {
        if k.contains(['\n', '\r', ':']) || v.contains(['\n', '\r']) {
            continue; // a header that could smuggle another line is dropped
        }
        cfg.push_str(&format!("header = {}\n", config_str(&format!("{k}: {v}"))));
    }
    if let Some(b) = &req.body {
        cfg.push_str(&format!("data-raw = {}\n", config_str(b)));
    }
    cfg
}

pub fn send(req: &Request) -> Result<Response, Failure> {
    let mut child = Command::new("/usr/bin/curl")
        .args(["-q", "-sS", "-i", "--no-buffer", "--http1.1", "-H", "Expect:", "--max-time"])
        .arg(req.timeout.as_secs().max(1).to_string())
        .args(["-K", "-"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| Failure::Unreachable)?;
    {
        let mut stdin = child.stdin.take().ok_or(Failure::Unreachable)?;
        if stdin.write_all(config(req).as_bytes()).is_err() {
            let _ = child.kill();
            let _ = child.wait();
            return Err(Failure::Unreachable);
        }
    } // stdin closed: curl starts
    let mut body = BufReader::new(child.stdout.take().ok_or(Failure::Unreachable)?);
    match read_head(&mut body) {
        Some((status, content_type)) => Ok(Response { status, content_type, body, child }),
        None => {
            // No head: curl gave up. Its exit code tells a time-out (28) from the rest.
            let code = child.wait().ok().and_then(|s| s.code());
            Err(if code == Some(28) { Failure::Timeout } else { Failure::Unreachable })
        }
    }
}

/// Reads response heads until the final one (skipping `100 Continue` and redirects curl shows) and returns its
/// status and content type.
fn read_head(r: &mut impl BufRead) -> Option<(u16, String)> {
    loop {
        let mut line = String::new();
        if r.read_line(&mut line).ok()? == 0 {
            return None;
        }
        let status: u16 = line.split_whitespace().nth(1)?.parse().ok()?;
        let mut ctype = String::new();
        loop {
            let mut h = String::new();
            if r.read_line(&mut h).ok()? == 0 {
                return None;
            }
            let h = h.trim_end();
            if h.is_empty() {
                break;
            }
            if let Some((k, v)) = h.split_once(':') {
                if k.trim().eq_ignore_ascii_case("content-type") {
                    ctype = v.trim().to_string();
                }
            }
        }
        if !(100..200).contains(&status) {
            return Some((status, ctype));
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
            timeout: Duration::from_secs(5),
        };
        assert_eq!(
            config(&req),
            "url = \"https://x.io/v1/chat\"\nrequest = \"POST\"\nheader = \"authorization: Bearer k\\\"1\"\ndata-raw = \"{\\\"a\\\":\\\"b\\\\nc\\\"}\"\n"
        );
    }

    #[test]
    fn head_skips_continue() {
        let mut r: &[u8] = b"HTTP/1.1 100 Continue\r\n\r\nHTTP/2 429 \r\ncontent-type: application/json\r\nx: y\r\n\r\nbody";
        assert_eq!(read_head(&mut r), Some((429, "application/json".into())));
        assert_eq!(r, b"body");
    }
}
