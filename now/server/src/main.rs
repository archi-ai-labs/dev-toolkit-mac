//! NOW server, Rust side. Listens on the public port (the AI port, 4400 by default) and answers what has moved
//! to Rust: the dashboard's files, the AI port (`/v1/*`, `/api/ai*`), voice (`/api/tts*`, `/v1/audio/*`) and `/api/ping` when Node is absent. Everything else is passed to the Node
//! server, which runs as a child on a private port until its parts are moved here one by one.
//!
//! Environment: `NOW_PORT` (public port), `NOW_ROOT` (folder holding `public/` and `server.js`, default: the
//! folder above this binary's), `NOW_NODE` (Node interpreter; unset or empty when the Mac has none).

mod ai;
mod catalog;
mod http;
mod json;
mod node;
mod statics;
mod tts;
mod upstream;

use std::io::{self, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;
use std::time::Duration;

use node::Node;

struct App {
    root: PathBuf,
    public: PathBuf,
    node: Arc<Node>,
    ai: ai::Ai,
    tts: Arc<tts::Tts>,
}

fn main() {
    let port: u16 = std::env::var("NOW_PORT").ok().and_then(|p| p.parse().ok()).unwrap_or(4400);
    let root = std::env::var_os("NOW_ROOT").map(PathBuf::from).unwrap_or_else(default_root);
    let node_path = std::env::var_os("NOW_NODE").filter(|s| !s.is_empty()).map(PathBuf::from);

    // Bind before starting Node, so a second copy fails here instead of starting a stray Node.
    let listener = match TcpListener::bind(("127.0.0.1", port)) {
        Ok(l) => l,
        Err(e) => {
            eprintln!("now-server: port {port} is taken ({e}); the dashboard may already be running");
            std::process::exit(1);
        }
    };
    node::stop_child_on_exit();
    let node = Node::start(node_path, root.clone(), port);
    let app = Arc::new(App { public: root.join("public"), root, node, ai: ai::Ai::new(port), tts: tts::Tts::new(port) });
    eprintln!("now-server: http://localhost:{port} (files from {})", app.root.display());

    for conn in listener.incoming() {
        let Ok(stream) = conn else { continue };
        let app = app.clone();
        thread::spawn(move || {
            if let Err(e) = handle(&app, stream) {
                if e.kind() != io::ErrorKind::BrokenPipe && e.kind() != io::ErrorKind::ConnectionReset {
                    eprintln!("now-server: {e}");
                }
            }
        });
    }
}

/// `<root>/bin/now-server` → `<root>`.
fn default_root() -> PathBuf {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent()?.parent().map(PathBuf::from))
        .unwrap_or_else(|| PathBuf::from("."))
}

fn handle(app: &App, mut client: TcpStream) -> io::Result<()> {
    client.set_read_timeout(Some(Duration::from_secs(30)))?;
    let Some((head, early_body)) = (match http::read_head(&mut client) {
        Ok(h) => h,
        Err(e) if e.kind() == io::ErrorKind::InvalidData => return http::respond_text(&mut client, 400, "bad request"),
        Err(e) => return Err(e),
    }) else {
        return Ok(());
    };
    client.set_read_timeout(None)?;
    let path = head.path().to_string();

    // Before the AI port: /v1/audio/* is voice, not a model provider.
    if tts::is_tts_path(&path) {
        return app.tts.handle(&head, &early_body, &mut client);
    }
    if ai::is_ai_path(&path) {
        return app.ai.handle(&head, &early_body, &mut client);
    }
    if is_node_path(&path) {
        if path == "/api/ping" && !app.node.present() {
            let body = format!("{{\"ok\":true,\"pid\":{},\"ready\":true,\"engine\":\"rust\",\"node\":false}}", std::process::id());
            return http::respond_json(&mut client, 200, &body);
        }
        return proxy(app, client, &head, &early_body);
    }
    serve_file(app, &mut client, &path)
}

/// Routes still answered by Node: the rest of the API and MCP. Everything else is a file of the dashboard.
fn is_node_path(path: &str) -> bool {
    path.starts_with("/api/") || path == "/mcp" || path.starts_with("/mcp/")
}

fn serve_file(app: &App, client: &mut TcpStream, path: &str) -> io::Result<()> {
    match statics::resolve(&app.public, path) {
        statics::Found::BadPath => http::respond_text(client, 400, "đường dẫn hỏng"),
        statics::Found::Forbidden => http::respond_text(client, 403, "forbidden"),
        statics::Found::File { path, mime } => match std::fs::read(&path) {
            Ok(data) => http::respond(client, 200, &[("Content-Type", mime), ("Cache-Control", "no-store")], &data),
            Err(_) => http::respond_text(client, 404, "không tìm thấy"),
        },
    }
}

/// Passes one request to Node and streams the answer back as it comes (SSE and AI streams included).
fn proxy(app: &App, mut client: TcpStream, head: &http::Head, early_body: &[u8]) -> io::Result<()> {
    let Some(mut upstream) = app.node.connect(Duration::from_secs(8)) else {
        let msg = if app.node.present() { "Node không trả lời." } else { "Phần này còn cần Node.js 18.10 trở lên." };
        return http::respond_json(&mut client, 503, &format!("{{\"error\":{}}}", http::json_str(msg)));
    };
    upstream.write_all(&head.to_bytes_closing())?;
    upstream.write_all(early_body)?;

    // Rest of the request body, client → Node, on its own thread; the answer, Node → client, here.
    let mut client_in = client.try_clone()?;
    let mut upstream_out = upstream.try_clone()?;
    let pump = thread::spawn(move || {
        let _ = copy(&mut client_in, &mut upstream_out);
        let _ = upstream_out.shutdown(Shutdown::Write);
    });
    let result = copy(&mut upstream, &mut client);
    // Node closed (it was asked to): end both sides, which also stops the pump.
    let _ = client.shutdown(Shutdown::Both);
    let _ = upstream.shutdown(Shutdown::Both);
    let _ = pump.join();
    result.map(|_| ())
}

/// Like `io::copy`, but flushes after every read so a stream reaches the client at once.
fn copy(from: &mut impl Read, to: &mut impl Write) -> io::Result<u64> {
    let mut buf = [0u8; 16 * 1024];
    let mut total = 0;
    loop {
        let n = match from.read(&mut buf) {
            Ok(0) => return Ok(total),
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        };
        to.write_all(&buf[..n])?;
        to.flush()?;
        total += n as u64;
    }
}

#[cfg(test)]
mod tests {
    use super::is_node_path;

    #[test]
    fn routes() {
        for p in ["/api/state", "/api/ping", "/mcp"] {
            assert!(is_node_path(p), "{p}");
        }
        for p in ["/v1", "/v1/models", "/v1/chat/completions", "/api/ai", "/api/ai/live"] {
            assert!(super::ai::is_ai_path(p), "{p}");
        }
        for p in ["/", "/app.js", "/views/x.html", "/apix", "/mcpx", "/v10"] {
            assert!(!is_node_path(p), "{p}");
        }
    }
}
