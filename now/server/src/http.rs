//! Just enough HTTP/1.1 for a loopback server: read a request head, write a response.
//! Bodies are never parsed here; a proxied request's body is streamed through as bytes.

use std::io::{self, Read, Write};

/// Longest request head accepted. Node's default is 16 KB; the dashboard sends far less.
pub const MAX_HEAD: usize = 16 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Head {
    pub method: String,
    pub target: String,
    pub version: String,
    pub headers: Vec<(String, String)>,
}

#[allow(dead_code)] // query() and header() are for the routes moved next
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
        405 => "Method Not Allowed",
        431 => "Request Header Fields Too Large",
        500 => "Internal Server Error",
        502 => "Bad Gateway",
        503 => "Service Unavailable",
        _ => "",
    }
}

/// A JSON string literal, escaped.
pub fn json_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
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
    fn percent_decoding() {
        assert_eq!(decode("a%2Fb%20%C3%A9").as_deref(), Some("a/b é"));
        assert_eq!(decode("%E0%A4%A"), None);
        assert_eq!(decode("%zz"), None);
        assert_eq!(decode("%C3"), None);
    }

    #[test]
    fn json_escape() {
        assert_eq!(json_str("a\"b\\\n\u{1}"), "\"a\\\"b\\\\\\n\\u0001\"");
    }
}
