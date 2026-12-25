//! Just enough HTTP/1.1 for a loopback server: read a request head, write a response.
//! Bodies are never parsed here; a proxied request's body is streamed through as bytes.

use std::io::{self, Read, Write};
use std::net::{Shutdown, TcpStream};
use std::time::{Duration, Instant};

/// Longest request head accepted. Node's default is 16 KB; the dashboard sends far less.
pub const MAX_HEAD: usize = 16 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Head {
    pub method: String,
    pub target: String,
    pub version: String,
    pub headers: Vec<(String, String)>,
}

impl Head {
    /// The path part of the target, before any `?`.
    pub fn path(&self) -> &str {
        self.target.split(['?', '#']).next().unwrap_or("")
    }

    /// Value of the query parameter `key`, percent-decoded. `None` when absent.
    pub fn query(&self, key: &str) -> Option<String> {
        let q = self.target.split_once('?')?.1.split('#').next()?;
        q.split('&').find_map(|pair| {
            let (k, v) = pair.split_once('=').unwrap_or((pair, ""));
            (decode(&k.replace('+', " ")).as_deref() == Some(key)).then(|| decode(&v.replace('+', " ")).unwrap_or_default())
        })
    }

    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers.iter().find(|(k, _)| k.eq_ignore_ascii_case(name)).map(|(_, v)| v.as_str())
    }

    /// The head as bytes again, with `Connection: close` in place of any connection header, so the other end
    /// answers one request and closes: that ends a proxied exchange without parsing the response.
    pub fn to_bytes_closing(&self) -> Vec<u8> {
        let mut out = format!("{} {} {}\r\n", self.method, self.target, self.version);
        for (k, v) in &self.headers {
            if k.eq_ignore_ascii_case("connection") || k.eq_ignore_ascii_case("keep-alive") {
                continue;
            }
            out.push_str(&format!("{k}: {v}\r\n"));
        }
        out.push_str("Connection: close\r\n\r\n");
        out.into_bytes()
    }
}

/// Reads up to the end of the head. Returns the head and any body bytes read past it.
/// `Ok(None)` when the client closed before sending anything.
pub fn read_head(stream: &mut impl Read) -> io::Result<Option<(Head, Vec<u8>)>> {
    let mut buf = Vec::with_capacity(1024);
    let mut chunk = [0u8; 4096];
    loop {
        if let Some(end) = find(&buf, b"\r\n\r\n") {
            let head = parse_head(&buf[..end]).ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "bad request head"))?;
            return Ok(Some((head, buf[end + 4..].to_vec())));
        }
        if buf.len() > MAX_HEAD {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "request head too large"));
        }
        let n = stream.read(&mut chunk)?;
        if n == 0 {
            return if buf.is_empty() { Ok(None) } else { Err(io::ErrorKind::UnexpectedEof.into()) };
        }
        buf.extend_from_slice(&chunk[..n]);
    }
}

pub fn parse_head(bytes: &[u8]) -> Option<Head> {
    let text = std::str::from_utf8(bytes).ok()?;
    let mut lines = text.split("\r\n");
    let mut first = lines.next()?.split(' ');
    let (method, target, version) = (first.next()?, first.next()?, first.next()?);
    if first.next().is_some() || method.is_empty() || !target.starts_with('/') || !version.starts_with("HTTP/1.") {
        return None;
    }
    let mut headers = Vec::new();
    for line in lines {
        let (k, v) = line.split_once(':')?;
        if k.is_empty() || k.contains(' ') {
            return None;
        }
        headers.push((k.to_string(), v.trim().to_string()));
    }
    Some(Head { method: method.into(), target: target.into(), version: version.into(), headers })
}

fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).position(|w| w == needle)
}

pub enum BodyError {
    TooLarge,
    Io(io::Error),
}

/// The request body: by Content-Length or chunked, at most `limit` bytes. Answers `Expect: 100-continue` first.
pub fn read_body(stream: &mut (impl Read + Write), head: &Head, early: &[u8], limit: usize) -> Result<Vec<u8>, BodyError> {
    let chunked = head.header("transfer-encoding").is_some_and(|t| t.to_ascii_lowercase().contains("chunked"));
    let len: usize = head.header("content-length").and_then(|v| v.trim().parse().ok()).unwrap_or(0);
    if !chunked && len > limit {
        return Err(BodyError::TooLarge); // before the 100: a caller that waits for it never sends the body
    }
    if head.header("expect").is_some_and(|e| e.eq_ignore_ascii_case("100-continue")) {
        stream.write_all(b"HTTP/1.1 100 Continue\r\n\r\n").map_err(BodyError::Io)?;
    }
    let mut buf = early.to_vec();
    let mut chunk = [0u8; 64 * 1024];
    let mut more = |buf: &mut Vec<u8>, stream: &mut dyn Read| -> Result<bool, BodyError> {
        let n = stream.read(&mut chunk).map_err(BodyError::Io)?;
        buf.extend_from_slice(&chunk[..n]);
        Ok(n > 0)
    };
    if !chunked {
        buf.reserve_exact(len.saturating_sub(buf.len()));
        while buf.len() < len {
            if !more(&mut buf, stream)? {
                return Err(BodyError::Io(io::ErrorKind::UnexpectedEof.into()));
            }
        }
        buf.truncate(len);
        return Ok(buf);
    }
    // Chunked: size line, data, CRLF; a zero size ends it (trailers are skipped).
    let mut out = Vec::new();
    let mut pos = 0;
    loop {
        let line_end = loop {
            if let Some(i) = find(&buf[pos..], b"\r\n") {
                break pos + i;
            }
            if buf.len() - pos > 1024 || !more(&mut buf, stream)? {
                return Err(BodyError::Io(io::ErrorKind::InvalidData.into()));
            }
        };
        let size_text = std::str::from_utf8(&buf[pos..line_end]).unwrap_or("").split(';').next().unwrap_or("").trim().to_string();
        let size = usize::from_str_radix(&size_text, 16).map_err(|_| BodyError::Io(io::ErrorKind::InvalidData.into()))?;
        pos = line_end + 2;
        if size == 0 {
            return Ok(out);
        }
        if out.len() + size > limit {
            return Err(BodyError::TooLarge);
        }
        while buf.len() < pos + size + 2 {
            if !more(&mut buf, stream)? {
                return Err(BodyError::Io(io::ErrorKind::UnexpectedEof.into()));
            }
        }
        out.extend_from_slice(&buf[pos..pos + size]);
        pos += size + 2;
        if pos > 256 * 1024 {
            buf.drain(..pos); // what was copied out is not kept twice
            pos = 0;
        }
    }
}

/// After an answer that did not wait for the whole request: closing now would reset the connection, and most callers
/// would see only that. So the rest is read and thrown away until the caller has seen the answer and closed.
pub fn linger(stream: &mut TcpStream) {
    let _ = stream.shutdown(Shutdown::Write);
    let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
    let until = Instant::now() + Duration::from_secs(30);
    let mut chunk = [0u8; 64 * 1024];
    while Instant::now() < until && matches!(stream.read(&mut chunk), Ok(n) if n > 0) {}
}

/// A response sent as it is made: head first, then chunks, then the end.
pub struct Chunked<'a, W: Write> {
    out: &'a mut W,
}

impl<'a, W: Write> Chunked<'a, W> {
    pub fn start(out: &'a mut W, status: u16, content_type: &str, extra: &[(String, String)]) -> io::Result<Self> {
        let mut head = format!("HTTP/1.1 {status} {}\r\nContent-Type: {content_type}\r\n", reason(status));
        for (k, v) in extra {
            head.push_str(&format!("{k}: {v}\r\n"));
        }
        head.push_str("Cache-Control: no-cache\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n");
        out.write_all(head.as_bytes())?;
        out.flush()?;
        Ok(Chunked { out })
    }
    /// One write per chunk: several small ones would wait for each other in the network stack.
    pub fn send(&mut self, data: &[u8]) -> io::Result<()> {
        if data.is_empty() {
            return Ok(());
        }
        let mut chunk = format!("{:x}\r\n", data.len()).into_bytes();
        chunk.extend_from_slice(data);
        chunk.extend_from_slice(b"\r\n");
        self.out.write_all(&chunk)?;
        self.out.flush()
    }
    pub fn finish(self) -> io::Result<()> {
        self.out.write_all(b"0\r\n\r\n")?;
        self.out.flush()
    }
}

/// Percent-decoding as `decodeURIComponent` does it: `None` for a broken escape or bytes that are not UTF-8.
pub fn decode(s: &str) -> Option<String> {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' {
            let hex = std::str::from_utf8(b.get(i + 1..i + 3)?).ok()?;
            out.push(u8::from_str_radix(hex, 16).ok()?);
            i += 3;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

/// Writes a whole response and closes the exchange (`Connection: close`).
pub fn respond(stream: &mut impl Write, status: u16, headers: &[(&str, &str)], body: &[u8]) -> io::Result<()> {
    let mut head = format!("HTTP/1.1 {status} {}\r\n", reason(status));
    for (k, v) in headers {
        head.push_str(&format!("{k}: {v}\r\n"));
    }
    head.push_str(&format!("Content-Length: {}\r\nConnection: close\r\n\r\n", body.len()));
    stream.write_all(head.as_bytes())?;
    stream.write_all(body)?;
    stream.flush()
}

pub fn respond_json(stream: &mut impl Write, status: u16, json: &str) -> io::Result<()> {
    respond(stream, status, &[("Content-Type", "application/json; charset=utf-8"), ("Cache-Control", "no-store")], json.as_bytes())
}

pub fn respond_text(stream: &mut impl Write, status: u16, text: &str) -> io::Result<()> {
    respond(stream, status, &[("Content-Type", "text/plain; charset=utf-8")], text.as_bytes())
}

fn reason(status: u16) -> &'static str {
    match status {
        200 => "OK",
        400 => "Bad Request",
        403 => "Forbidden",
        404 => "Not Found",
        201 => "Created",
        401 => "Unauthorized",
        405 => "Method Not Allowed",
        409 => "Conflict",
        413 => "Payload Too Large",
        429 => "Too Many Requests",
        504 => "Gateway Timeout",
        431 => "Request Header Fields Too Large",
        500 => "Internal Server Error",
        502 => "Bad Gateway",
        503 => "Service Unavailable",
        _ => "",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn head_and_query() {
        let h = parse_head(b"GET /api/state?force=1&lang=vi&q=a%20b+c HTTP/1.1\r\nHost: x\r\nConnection: keep-alive").unwrap();
        assert_eq!(h.path(), "/api/state");
        assert_eq!(h.query("lang").as_deref(), Some("vi"));
        assert_eq!(h.query("force").as_deref(), Some("1"));
        assert_eq!(h.query("q").as_deref(), Some("a b c"));
        assert_eq!(h.query("missing"), None);
        assert_eq!(h.header("host"), Some("x"));
        let again = String::from_utf8(h.to_bytes_closing()).unwrap();
        assert!(again.starts_with("GET /api/state?force=1&lang=vi&q=a%20b+c HTTP/1.1\r\nHost: x\r\n"));
        assert!(again.ends_with("Connection: close\r\n\r\n") && !again.contains("keep-alive"));
    }

    #[test]
    fn bad_heads() {
        assert!(parse_head(b"GET\r\n").is_none());
        assert!(parse_head(b"GET x HTTP/1.1").is_none());
        assert!(parse_head(b"GET / HTTP/2").is_none());
        assert!(parse_head(b"GET / HTTP/1.1\r\nno colon").is_none());
    }

    #[test]
    fn read_head_keeps_body_bytes() {
        let mut r: &[u8] = b"POST /api/open HTTP/1.1\r\nContent-Length: 4\r\n\r\nbody";
        let (h, rest) = read_head(&mut r).unwrap().unwrap();
        assert_eq!(h.method, "POST");
        assert_eq!(rest, b"body");
        let mut empty: &[u8] = b"";
        assert!(read_head(&mut empty).unwrap().is_none());
    }

    #[test]
    fn bodies() {
        let h = parse_head(b"POST / HTTP/1.1\r\nContent-Length: 5").unwrap();
        let mut s = std::io::Cursor::new(b"lo".to_vec());
        assert_eq!(read_body(&mut s, &h, b"hel", 100).ok().unwrap(), b"hello");
        assert!(matches!(read_body(&mut std::io::Cursor::new(vec![]), &h, b"", 4), Err(BodyError::TooLarge)));
        let c = parse_head(b"POST / HTTP/1.1\r\nTransfer-Encoding: chunked").unwrap();
        let mut s = std::io::Cursor::new(b"3\r\nlo!\r\n0\r\n\r\n".to_vec());
        assert_eq!(read_body(&mut s, &c, b"2;x=1\r\nhe\r\n", 100).ok().unwrap(), b"helo!");
        let mut s = std::io::Cursor::new(format!("{0:x}\r\n{1}\r\n", 200_000, "x".repeat(200_000)).repeat(3).into_bytes());
        s.get_mut().extend_from_slice(b"0\r\n\r\n");
        assert_eq!(read_body(&mut s, &c, b"", 600_000).ok().unwrap().len(), 600_000);
        s.set_position(0);
        assert!(matches!(read_body(&mut s, &c, b"", 599_999), Err(BodyError::TooLarge)));
        // Too large and still waiting to be told to send: it is not told to.
        let e = parse_head(b"POST / HTTP/1.1\r\nContent-Length: 5\r\nExpect: 100-continue").unwrap();
        let mut s = std::io::Cursor::new(vec![]);
        assert!(matches!(read_body(&mut s, &e, b"", 4), Err(BodyError::TooLarge)));
        assert!(s.get_ref().is_empty());
    }

    #[test]
    fn percent_decoding() {
        assert_eq!(decode("a%2Fb%20%C3%A9").as_deref(), Some("a/b é"));
        assert_eq!(decode("%E0%A4%A"), None);
        assert_eq!(decode("%zz"), None);
        assert_eq!(decode("%C3"), None);
    }
}
