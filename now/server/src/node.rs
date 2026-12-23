//! The Node server behind this one, for the routes not moved to Rust yet.
//! Started as a child on a free loopback port and started again if it exits. It shares this process's
//! group, so when launchd stops the job it stops Node too. No Node on the Mac: those routes answer 503.

use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicI32, AtomicU16, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

/// Pid of the running Node child, for the signal handler. 0 when none.
static CHILD: AtomicI32 = AtomicI32::new(0);

extern "C" {
    fn signal(sig: i32, handler: extern "C" fn(i32)) -> usize;
    fn kill(pid: i32, sig: i32) -> i32;
    fn _exit(code: i32) -> !;
}
const SIGINT: i32 = 2;
const SIGTERM: i32 = 15;

/// Stopping this server (launchd's SIGTERM, Ctrl-C) stops Node too, so no Node is left holding memory.
/// Only async-signal-safe calls in here.
extern "C" fn on_stop(sig: i32) {
    let pid = CHILD.load(Ordering::Relaxed);
    if pid > 0 {
        unsafe { kill(pid, SIGTERM) };
    }
    crate::tts::stop_children(); // a model download and the voice engine stop with this server too
    unsafe { _exit(128 + sig) }
}

pub fn stop_child_on_exit() {
    unsafe {
        signal(SIGTERM, on_stop);
        signal(SIGINT, on_stop);
    }
}

pub struct Node {
    port: AtomicU16, // 0 while no child is running
}

impl Node {
    /// Starts the supervisor. `node` is the interpreter (from the launcher's `find_node`), `None` when missing.
    pub fn start(node: Option<PathBuf>, root: PathBuf, public_port: u16) -> Arc<Node> {
        let me = Arc::new(Node { port: AtomicU16::new(0) });
        if let Some(node) = node {
            let me2 = me.clone();
            thread::spawn(move || me2.supervise(node, root, public_port));
        } else {
            eprintln!("now-server: no Node.js, only the parts already in Rust answer");
        }
        me
    }

    /// A Node already listening on `port`.
    #[cfg(test)]
    pub fn at(port: u16) -> Arc<Node> {
        Arc::new(Node { port: AtomicU16::new(port) })
    }

    pub fn present(&self) -> bool {
        self.port.load(Ordering::Relaxed) != 0
    }

    fn supervise(&self, node: PathBuf, root: PathBuf, public_port: u16) {
        let mut backoff = Duration::from_secs(1);
        loop {
            let Some(port) = free_port() else {
                thread::sleep(backoff);
                continue;
            };
            let started = Instant::now();
            let child = Command::new(&node)
                .args(["--max-semi-space-size=2", "--expose-gc", "server.js"])
                .current_dir(&root)
                .env("NOW_PORT", public_port.to_string())
                .env("NOW_LISTEN_PORT", port.to_string())
                .env("MallocSpaceEfficient", "1")
                .stdin(Stdio::null())
                .spawn();
            match child {
                Ok(mut child) => {
                    CHILD.store(child.id() as i32, Ordering::Relaxed);
                    self.port.store(port, Ordering::Relaxed);
                    let status = child.wait();
                    self.port.store(0, Ordering::Relaxed);
                    CHILD.store(0, Ordering::Relaxed);
                    eprintln!("now-server: Node exited ({status:?}), starting it again");
                }
                Err(e) => eprintln!("now-server: could not start Node at {}: {e}", node.display()),
            }
            // A crash right after start would otherwise spin: wait longer each time, up to a minute.
            backoff = if started.elapsed() > Duration::from_secs(60) { Duration::from_secs(1) } else { (backoff * 2).min(Duration::from_secs(60)) };
            thread::sleep(backoff);
        }
    }

    /// A connection to Node, waiting up to `wait` while it is still starting.
    pub fn connect(&self, wait: Duration) -> Option<TcpStream> {
        let deadline = Instant::now() + wait;
        loop {
            let port = self.port.load(Ordering::Relaxed);
            if port != 0 {
                if let Ok(s) = TcpStream::connect(SocketAddr::from(([127, 0, 0, 1], port))) {
                    return Some(s);
                }
            }
            if Instant::now() >= deadline {
                return None;
            }
            thread::sleep(Duration::from_millis(100));
        }
    }
}

fn free_port() -> Option<u16> {
    TcpListener::bind("127.0.0.1:0").ok()?.local_addr().ok().map(|a| a.port())
}
