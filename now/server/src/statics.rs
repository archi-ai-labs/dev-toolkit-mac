//! The dashboard's own files from `public/`, as `serveStatic` in server.js serves them.

use std::path::{Path, PathBuf};

pub enum Found {
    File { path: PathBuf, mime: &'static str },
    BadPath,   // 400: a broken percent escape
    Forbidden, // 403: outside public/
}

/// Maps a URL path to a file under `public`, without touching the disk.
/// `..` segments are resolved first, as `path.join` does, and anything that ends outside `public` is refused.
pub fn resolve(public: &Path, url_path: &str) -> Found {
    let rel = if url_path == "/" {
        "index.html".to_string()
    } else {
        match crate::http::decode(url_path) {
            Some(s) => s.trim_start_matches('/').to_string(),
            None => return Found::BadPath,
        }
    };
    let mut parts: Vec<&str> = Vec::new();
    for seg in rel.split('/') {
        match seg {
            "" | "." => {}
            ".." => {
                if parts.pop().is_none() {
                    return Found::Forbidden;
                }
            }
            s if s.contains('\0') => return Found::Forbidden,
            s => parts.push(s),
        }
    }
    if parts.is_empty() {
        return Found::Forbidden; // public/ itself
    }
    let path = parts.iter().fold(public.to_path_buf(), |p, s| p.join(s));
    let mime = mime(path.extension().and_then(|e| e.to_str()).unwrap_or(""));
    Found::File { path, mime }
}

fn mime(ext: &str) -> &'static str {
    match ext {
        "html" => "text/html; charset=utf-8",
        "js" => "text/javascript; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "svg" => "image/svg+xml",
        "png" => "image/png",
        "json" => "application/json; charset=utf-8",
        // Without this type the browser ignores the manifest, and the web app's Dock icon and name fall back silently.
        "webmanifest" => "application/manifest+json; charset=utf-8",
        "woff2" => "font/woff2",
        _ => "application/octet-stream",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn file(p: &str) -> Option<(String, &'static str)> {
        match resolve(Path::new("/pub"), p) {
            Found::File { path, mime } => Some((path.to_string_lossy().into_owned(), mime)),
            _ => None,
        }
    }

    #[test]
    fn maps_paths() {
        assert_eq!(file("/"), Some(("/pub/index.html".into(), "text/html; charset=utf-8")));
        assert_eq!(file("/lib/a.js").unwrap().0, "/pub/lib/a.js");
        assert_eq!(file("//views/./x.css").unwrap(), ("/pub/views/x.css".into(), "text/css; charset=utf-8"));
        assert_eq!(file("/a/../b.png").unwrap().0, "/pub/b.png");
        assert_eq!(file("/manifest.webmanifest").unwrap().1, "application/manifest+json; charset=utf-8");
        assert_eq!(file("/x.bin").unwrap().1, "application/octet-stream");
        assert_eq!(file("/t%C3%AAn.html").unwrap().0, "/pub/tên.html");
    }

    #[test]
    fn refuses_escapes() {
        assert!(matches!(resolve(Path::new("/pub"), "/../etc/passwd"), Found::Forbidden));
        assert!(matches!(resolve(Path::new("/pub"), "/%2e%2e/etc/passwd"), Found::Forbidden));
        assert!(matches!(resolve(Path::new("/pub"), "/a/../../x"), Found::Forbidden));
        assert!(matches!(resolve(Path::new("/pub"), "//"), Found::Forbidden));
        assert!(matches!(resolve(Path::new("/pub"), "/%zz"), Found::BadPath));
    }
}
