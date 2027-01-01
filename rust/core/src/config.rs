//! Paths, credentials and the local database key.

use crate::json::Json;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone)]
pub struct Config {
    pub api_id: i64,
    pub api_hash: String,
    pub data_dir: PathBuf,
    pub language: String,
    pub app_version: String,
}

impl Config {
    pub fn database_dir(&self) -> PathBuf {
        self.data_dir.join("tdlib")
    }
    pub fn files_dir(&self) -> PathBuf {
        self.data_dir.join("files")
    }

    /// `setTdlibParameters` request. Message and file databases stay off:
    /// TDLib re-fetches history on demand, which keeps disk and RAM small.
    pub fn parameters_request(&self, key_base64: &str) -> Json {
        Json::obj([
            ("@type", "setTdlibParameters".into()),
            ("use_test_dc", false.into()),
            (
                "database_directory",
                self.database_dir().to_string_lossy().into_owned().into(),
            ),
            (
                "files_directory",
                self.files_dir().to_string_lossy().into_owned().into(),
            ),
            ("database_encryption_key", key_base64.into()),
            ("use_file_database", false.into()),
            ("use_chat_info_database", true.into()),
            ("use_message_database", false.into()),
            ("use_secret_chats", true.into()),
            ("api_id", self.api_id.into()),
            ("api_hash", self.api_hash.as_str().into()),
            ("system_language_code", self.language.as_str().into()),
            ("device_model", "Desktop".into()),
            ("system_version", std::env::consts::OS.into()),
            ("application_version", self.app_version.as_str().into()),
        ])
    }
}

/// Per-user data directory (`%APPDATA%\Cloudora` or `~/.local/share/cloudora`).
pub fn default_data_dir() -> PathBuf {
    if cfg!(windows) {
        std::env::var_os("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("."))
            .join("Cloudora")
    } else {
        std::env::var_os("XDG_DATA_HOME")
            .map(PathBuf::from)
            .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".local/share")))
            .unwrap_or_else(|| PathBuf::from("."))
            .join("cloudora")
    }
}

/// Reads the database key, creating a random 256-bit one on first run.
pub fn load_or_create_key(dir: &Path) -> io::Result<String> {
    fs::create_dir_all(dir)?;
    let path = dir.join("db.key");
    if let Ok(existing) = fs::read_to_string(&path) {
        let t = existing.trim();
        if base64_decode(t).map(|b| b.len() == 32).unwrap_or(false) {
            return Ok(t.to_string());
        }
    }
    let mut bytes = [0u8; 32];
    fill_random(&mut bytes)?;
    let key = base64_encode(&bytes);
    fs::write(&path, &key)?;
    restrict_permissions(&path);
    Ok(key)
}

#[cfg(unix)]
fn restrict_permissions(p: &Path) {
    use std::os::unix::fs::PermissionsExt;
    let _ = fs::set_permissions(p, fs::Permissions::from_mode(0o600));
}
#[cfg(not(unix))]
fn restrict_permissions(_: &Path) {}

#[cfg(unix)]
fn fill_random(buf: &mut [u8]) -> io::Result<()> {
    use std::io::Read;
    fs::File::open("/dev/urandom")?.read_exact(buf)
}

#[cfg(windows)]
fn fill_random(buf: &mut [u8]) -> io::Result<()> {
    #[link(name = "advapi32")]
    extern "system" {
        // RtlGenRandom, exported as SystemFunction036.
        fn SystemFunction036(buffer: *mut u8, len: u32) -> u8;
    }
    let ok = unsafe { SystemFunction036(buf.as_mut_ptr(), buf.len() as u32) };
    if ok != 0 {
        Ok(())
    } else {
        Err(io::Error::other("RtlGenRandom failed"))
    }
}

const B64: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

/// `n` random bytes as lowercase hex (salts).
pub fn random_hex(n: usize) -> String {
    let mut buf = vec![0u8; n];
    if fill_random(&mut buf).is_err() {
        // Extremely unlikely; fall back to the clock so a salt is never empty.
        let t = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(1);
        for (i, b) in buf.iter_mut().enumerate() {
            *b = (t >> ((i % 16) * 8)) as u8;
        }
    }
    buf.iter().map(|b| format!("{b:02x}")).collect()
}

pub fn base64_encode(data: &[u8]) -> String {
    let mut out = String::with_capacity(data.len().div_ceil(3) * 4);
    for c in data.chunks(3) {
        let n = (c[0] as u32) << 16
            | (*c.get(1).unwrap_or(&0) as u32) << 8
            | *c.get(2).unwrap_or(&0) as u32;
        out.push(B64[(n >> 18) as usize & 63] as char);
        out.push(B64[(n >> 12) as usize & 63] as char);
        out.push(if c.len() > 1 {
            B64[(n >> 6) as usize & 63] as char
        } else {
            '='
        });
        out.push(if c.len() > 2 {
            B64[n as usize & 63] as char
        } else {
            '='
        });
    }
    out
}

pub fn base64_decode(s: &str) -> Option<Vec<u8>> {
    let s = s.trim_end_matches('=');
    let mut out = Vec::with_capacity(s.len() * 3 / 4);
    let (mut acc, mut bits) = (0u32, 0u32);
    for ch in s.bytes() {
        let v = B64.iter().position(|&b| b == ch)? as u32;
        acc = acc << 6 | v;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((acc >> bits) as u8);
            acc &= (1 << bits) - 1;
        }
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base64_roundtrip() {
        for n in 0..70usize {
            let data: Vec<u8> = (0..n).map(|i| (i * 37 + 11) as u8).collect();
            assert_eq!(base64_decode(&base64_encode(&data)).unwrap(), data, "{n}");
        }
        assert_eq!(base64_encode(b"Man"), "TWFu");
        assert_eq!(base64_encode(b"Ma"), "TWE=");
        assert!(base64_decode("@@@@").is_none());
    }

    #[test]
    fn key_is_created_once_and_reused() {
        let dir = std::env::temp_dir().join(format!("cloudora-key-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let a = load_or_create_key(&dir).unwrap();
        let b = load_or_create_key(&dir).unwrap();
        assert_eq!(a, b);
        assert_eq!(base64_decode(&a).unwrap().len(), 32);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn parameters_keep_databases_small() {
        let cfg = Config {
            api_id: 1,
            api_hash: "h".into(),
            data_dir: "/d".into(),
            language: "bn".into(),
            app_version: "0.1".into(),
        };
        let r = cfg.parameters_request("k");
        assert_eq!(r.kind(), "setTdlibParameters");
        assert_eq!(r.get("use_message_database").as_bool(), Some(false));
        assert_eq!(r.get("api_id").as_i64(), Some(1));
    }
}
