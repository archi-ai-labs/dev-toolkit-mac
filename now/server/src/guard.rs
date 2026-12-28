//! Who may call this port: programs on this Mac, and pages this port served itself. Checked once, before routing.
//!
//! Listening on loopback is not enough: the browser runs on this Mac too, so a page from elsewhere can send
//! requests here. Two headers tell, both set by the browser and out of a page's reach:
//! - `Host` must be this Mac's own name with this port; another domain pointed at this Mac is refused.
//! - `Origin`, when sent, must be this port. The app, curl and MCP clients send none and pass.
//!
//! A request that came through a proxy or a tunnel is refused too: `cloudflared` is told to rewrite `Host` to
//! localhost (devtools/macos/Tools/Tunnel.swift), so only the headers it adds give it away.
//!
//! src/origin.js keeps the same rule for Node; change both together.

use crate::http::Head;

const NAMES: [&str; 3] = ["localhost", "127.0.0.1", "[::1]"];

pub fn allowed(head: &Head, port: u16) -> bool {
    let all = |name: &'static str| head.headers.iter().filter(move |(k, _)| k.eq_ignore_ascii_case(name)).map(|(_, v)| v.as_str());
    if head.headers.iter().any(|(k, _)| from_proxy(k)) {
        return false;
    }
    let mut hosts = all("host");
    let (Some(host), None) = (hosts.next(), hosts.next()) else { return false };
    ours(&host.to_ascii_lowercase(), port) && all("origin").all(|o| o.strip_prefix("http://").is_some_and(|h| ours(h, port)))
}

/// A header only a proxy or a tunnel adds. A program calling this Mac directly sends none of them.
fn from_proxy(name: &str) -> bool {
    let name = name.to_ascii_lowercase();
    name.starts_with("cf-") || name.starts_with("x-forwarded-") || ["cdn-loop", "forwarded", "via", "x-real-ip"].contains(&name.as_str())
}

/// `host` is this Mac with this port. Browsers leave the port out when it is 80.
fn ours(host: &str, port: u16) -> bool {
    NAMES.iter().any(|n| host.strip_prefix(n).is_some_and(|rest| rest == format!(":{port}") || (port == 80 && rest.is_empty())))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ok(port: u16, headers: &[(&str, &str)]) -> bool {
        let headers = headers.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect();
        allowed(&Head { method: "POST".into(), target: "/api/ai".into(), version: "HTTP/1.1".into(), headers }, port)
    }

    #[test]
    fn hosts() {
        for h in ["localhost:4400", "LocalHost:4400", "127.0.0.1:4400", "[::1]:4400"] {
            assert!(ok(4400, &[("host", h)]), "{h}");
        }
        for h in ["", "localhost", "localhost:4401", "localhost:44000", "elsewhere.example:4400", "localhost.elsewhere.example:4400", "10.0.0.2:4400"] {
            assert!(!ok(4400, &[("Host", h)]), "{h}");
        }
        assert!(!ok(4400, &[]));
        assert!(!ok(4400, &[("Host", "localhost:4400"), ("Host", "elsewhere.example")]));
        assert!(ok(80, &[("Host", "localhost")]) && ok(80, &[("Host", "localhost:80"), ("Origin", "http://localhost")]));
    }

    #[test]
    fn proxies() {
        for h in ["Cf-Connecting-Ip", "cf-ray", "CF-Visitor", "Cdn-Loop", "X-Forwarded-For", "x-forwarded-host", "X-Forwarded-Proto", "Forwarded", "Via", "X-Real-Ip"] {
            assert!(!ok(4400, &[("Host", "localhost:4400"), (h, "x")]), "{h}");
        }
        for h in ["User-Agent", "Authorization", "X-Api-Key", "Anthropic-Version", "X-Stainless-Lang", "X-Agent-Name", "Mcp-Session-Id"] {
            assert!(ok(4400, &[("Host", "localhost:4400"), (h, "x")]), "{h}");
        }
    }

    #[test]
    fn origins() {
        let from = |o: &str| ok(4400, &[("Host", "localhost:4400"), ("origin", o)]);
        for o in ["http://localhost:4400", "http://127.0.0.1:4400", "http://[::1]:4400"] {
            assert!(from(o), "{o}");
        }
        for o in ["", "null", "https://elsewhere.example", "https://localhost:4400", "http://localhost", "http://localhost:4401", "http://localhost:4400.elsewhere.example"] {
            assert!(!from(o), "{o}");
        }
        assert!(!ok(4400, &[("Host", "localhost:4400"), ("Origin", "http://localhost:4400"), ("Origin", "null")]));
    }
}
