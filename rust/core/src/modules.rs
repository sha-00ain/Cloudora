//! Optional downloadable add-ons (voice encoder, calls engine, ...). They are not part of the base
//! app, so the installer stays small; the user taps "Download" and the app fetches, verifies
//! (SHA-256) and unpacks the module itself. The list comes from `modules/modules.txt` in the repo:
//! one module per line, `id|name|exe-file|url|sha256|size-kb`.

use crate::sha256::{hex, sha256};
use std::path::{Path, PathBuf};

pub const MANIFEST_URL: &str =
    "https://raw.githubusercontent.com/sha-00ain/Cloudora/main/modules/modules.txt";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Module {
    pub id: String,
    pub name: String,
    /// File inside the unpacked folder that proves the module is installed.
    pub file: String,
    pub url: String,
    pub sha256: String,
    pub size_kb: u64,
}

pub fn parse_manifest(text: &str) -> Vec<Module> {
    text.lines()
        .filter(|l| !l.trim().is_empty() && !l.trim_start().starts_with('#'))
        .filter_map(|l| {
            let p: Vec<&str> = l.split('|').map(str::trim).collect();
            if p.len() < 6 || !p[3].starts_with("https://") || p[4].len() != 64 {
                return None;
            }
            Some(Module {
                id: p[0].to_string(),
                name: p[1].to_string(),
                file: p[2].to_string(),
                url: p[3].to_string(),
                sha256: p[4].to_ascii_lowercase(),
                size_kb: p[5].parse().unwrap_or(0),
            })
        })
        .collect()
}

fn folder(base: &Path, id: &str) -> PathBuf {
    base.join("modules").join(id)
}

/// Path of the module's main file when it is installed.
pub fn installed(base: &Path, m: &Module) -> Option<PathBuf> {
    let p = folder(base, &m.id).join(&m.file);
    p.is_file().then_some(p)
}

/// Path by id and file name, for a module the app already knows about.
pub fn find_file(base: &Path, id: &str, file: &str) -> Option<PathBuf> {
    let p = folder(base, id).join(file);
    p.is_file().then_some(p)
}

/// Downloads, verifies and unpacks a module (blocking; run on a worker thread).
pub fn install(base: &Path, m: &Module) -> Result<PathBuf, String> {
    let dir = folder(base, &m.id);
    let _ = std::fs::create_dir_all(base.join("modules"));
    let zip = base.join("modules").join(format!("{}.zip.part", m.id));
    if !crate::notify::http_download(&m.url, &zip) {
        let _ = std::fs::remove_file(&zip);
        return Err("download failed".into());
    }
    let data = std::fs::read(&zip).map_err(|e| e.to_string())?;
    if hex(&sha256(&data)) != m.sha256 {
        let _ = std::fs::remove_file(&zip);
        return Err("checksum mismatch".into());
    }
    let _ = std::fs::remove_dir_all(&dir);
    let ok = crate::notify::unzip(&zip, &dir);
    let _ = std::fs::remove_file(&zip);
    if !ok {
        return Err("unpack failed".into());
    }
    installed(base, m).ok_or_else(|| "module file missing".into())
}

pub fn uninstall(base: &Path, id: &str) {
    let _ = std::fs::remove_dir_all(folder(base, id));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn manifest_rejects_bad_lines() {
        let h = "a".repeat(64);
        let t = format!("# comment\nvoice|Voice encoder|opusenc.exe|https://x.example/v.zip|{h}|600\nbad|line\nhttp|n|f|http://insecure/x.zip|{h}|1\nshort|n|f|https://x/y.zip|abc|1\n");
        let m = parse_manifest(&t);
        assert_eq!(m.len(), 1);
        assert_eq!((m[0].id.as_str(), m[0].size_kb), ("voice", 600));
    }

    #[test]
    fn installed_needs_the_file() {
        let d = std::env::temp_dir().join(format!("cloudora-mod-{}", std::process::id()));
        let m = Module {
            id: "t".into(),
            name: "T".into(),
            file: "t.exe".into(),
            url: "https://x".into(),
            sha256: "0".repeat(64),
            size_kb: 1,
        };
        assert!(installed(&d, &m).is_none());
        std::fs::create_dir_all(d.join("modules").join("t")).unwrap();
        std::fs::write(d.join("modules").join("t").join("t.exe"), b"x").unwrap();
        assert!(installed(&d, &m).is_some());
        uninstall(&d, "t");
        assert!(installed(&d, &m).is_none());
        let _ = std::fs::remove_dir_all(&d);
    }
}
