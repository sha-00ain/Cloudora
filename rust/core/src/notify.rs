//! Desktop notifications and "open with the default app", without crates.
//!
//! Windows: a hidden PowerShell shows a native toast (WinRT). Linux: notify-send.
//! A process is spawned only when a notification is actually shown.

use crate::config::base64_encode;
use std::path::Path;
use std::process::{Command, Stdio};

fn xml_escape(s: &str) -> String {
    s.chars()
        .filter(|c| !c.is_control() || *c == ' ')
        .map(|c| match c {
            '&' => "&amp;".to_string(),
            '<' => "&lt;".to_string(),
            '>' => "&gt;".to_string(),
            '"' => "&quot;".to_string(),
            '\'' => "&apos;".to_string(),
            c => c.to_string(),
        })
        .collect()
}

fn trim_chars(s: &str, max: usize) -> String {
    if s.chars().count() <= max {
        s.to_string()
    } else {
        s.chars().take(max - 1).collect::<String>() + "…"
    }
}

/// PowerShell script that shows a toast. Text is XML-escaped and placed inside a
/// here-string-free single-quoted literal (single quotes doubled).
pub fn toast_script(title: &str, body: &str) -> String {
    let xml = format!(
        "<toast><visual><binding template=\"ToastGeneric\"><text>{}</text><text>{}</text></binding></visual></toast>",
        xml_escape(&trim_chars(title, 80)),
        xml_escape(&trim_chars(body, 200)),
    )
    .replace('\'', "''");
    format!(
        "$ErrorActionPreference='Stop';\
         [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null;\
         [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null;\
         $x = New-Object Windows.Data.Xml.Dom.XmlDocument;\
         $x.LoadXml('{xml}');\
         $id = '{{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}}\\WindowsPowerShell\\v1.0\\powershell.exe';\
         [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($id).Show([Windows.UI.Notifications.ToastNotification]::new($x))"
    )
}

/// `-EncodedCommand` payload: UTF-16LE then base64.
pub fn encode_powershell(script: &str) -> String {
    let bytes: Vec<u8> = script
        .encode_utf16()
        .flat_map(|u| u.to_le_bytes())
        .collect();
    base64_encode(&bytes)
}

pub fn toast(title: &str, body: &str) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let _ = Command::new("powershell")
            .args([
                "-NoProfile",
                "-NonInteractive",
                "-WindowStyle",
                "Hidden",
                "-EncodedCommand",
            ])
            .arg(encode_powershell(&toast_script(title, body)))
            .creation_flags(0x0800_0000) // CREATE_NO_WINDOW
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
    #[cfg(not(windows))]
    {
        let _ = Command::new("notify-send")
            .arg("--")
            .arg(trim_chars(title, 80))
            .arg(trim_chars(body, 200))
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
}

/// Single-quoted PowerShell literal (quotes doubled, control characters dropped).
pub fn ps_quote(s: &str) -> String {
    let clean: String = s
        .chars()
        .filter(|c| !c.is_control() || *c == '\n')
        .collect();
    format!("'{}'", clean.replace('\'', "''"))
}

/// Arguments for `reg.exe` that add or remove the "start with Windows" entry.
pub fn autostart_args(on: bool, exe: &Path) -> Vec<String> {
    let key = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run".to_string();
    if on {
        vec![
            "add".into(),
            key,
            "/v".into(),
            "Cloudora".into(),
            "/t".into(),
            "REG_SZ".into(),
            "/d".into(),
            format!("\"{}\"", exe.display()),
            "/f".into(),
        ]
    } else {
        vec![
            "delete".into(),
            key,
            "/v".into(),
            "Cloudora".into(),
            "/f".into(),
        ]
    }
}

/// Windows only: adds or removes the autostart entry for the current user.
pub fn set_autostart(on: bool, exe: &Path) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let _ = Command::new("reg")
            .args(autostart_args(on, exe))
            .creation_flags(0x0800_0000)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
    #[cfg(not(windows))]
    {
        let _ = (on, exe);
    }
}

/// Opens a web link in the default browser; anything that is not a plain web link is ignored.
pub fn open_url(url: &str) {
    if crate::text::is_safe_url(url) {
        open_path(Path::new(url));
    }
}

/// Plain GET (used for the update check): PowerShell on Windows, curl elsewhere.
pub fn http_get(url: &str) -> Option<String> {
    if !url.starts_with("https://") {
        return None;
    }
    #[cfg(windows)]
    let out = {
        use std::os::windows::process::CommandExt;
        let script = format!(
            "$ProgressPreference='SilentlyContinue';(Invoke-WebRequest -UseBasicParsing -TimeoutSec 15 -Headers @{{'User-Agent'='Cloudora'}} -Uri {}).Content",
            ps_quote(url)
        );
        Command::new("powershell")
            .args([
                "-NoProfile",
                "-NonInteractive",
                "-WindowStyle",
                "Hidden",
                "-EncodedCommand",
            ])
            .arg(encode_powershell(&script))
            .creation_flags(0x0800_0000)
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .ok()?
    };
    #[cfg(not(windows))]
    let out = Command::new("curl")
        .args(["-fsSL", "--max-time", "15", "-A", "Cloudora", "--"])
        .arg(url)
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !out.status.success() || out.stdout.len() > 400_000 {
        return None;
    }
    String::from_utf8(out.stdout).ok()
}

#[cfg_attr(not(windows), allow(dead_code))]
fn powershell_hidden(script: &str) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        return Command::new("powershell")
            .args([
                "-NoProfile",
                "-NonInteractive",
                "-WindowStyle",
                "Hidden",
                "-EncodedCommand",
            ])
            .arg(encode_powershell(script))
            .creation_flags(0x0800_0000)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|s| s.success());
    }
    #[cfg(not(windows))]
    {
        let _ = script;
        false
    }
}

/// Downloads an https file to `dest` (PowerShell on Windows, curl elsewhere).
pub fn http_download(url: &str, dest: &Path) -> bool {
    if !url.starts_with("https://") {
        return false;
    }
    #[cfg(windows)]
    {
        let script = format!(
            "$ProgressPreference='SilentlyContinue';Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -Headers @{{'User-Agent'='Cloudora'}} -Uri {} -OutFile {}",
            ps_quote(url),
            ps_quote(&dest.to_string_lossy())
        );
        powershell_hidden(&script) && dest.is_file()
    }
    #[cfg(not(windows))]
    {
        Command::new("curl")
            .args(["-fsSL", "--max-time", "120", "-A", "Cloudora", "-o"])
            .arg(dest)
            .arg("--")
            .arg(url)
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|s| s.success())
    }
}

/// Unpacks a .zip into `dir` (Windows: Expand-Archive).
pub fn unzip(zip: &Path, dir: &Path) -> bool {
    #[cfg(windows)]
    {
        let script = format!(
            "Expand-Archive -Force -LiteralPath {} -DestinationPath {}",
            ps_quote(&zip.to_string_lossy()),
            ps_quote(&dir.to_string_lossy())
        );
        // Expand-Archive insists on a .zip extension.
        let tmp = zip.with_extension("zip");
        if std::fs::rename(zip, &tmp).is_err() {
            return false;
        }
        let script = script.replace(
            &ps_quote(&zip.to_string_lossy()),
            &ps_quote(&tmp.to_string_lossy()),
        );
        let ok = powershell_hidden(&script);
        let _ = std::fs::rename(&tmp, zip);
        ok
    }
    #[cfg(not(windows))]
    {
        Command::new("unzip")
            .args(["-qo"])
            .arg(zip)
            .arg("-d")
            .arg(dir)
            .status()
            .is_ok_and(|s| s.success())
    }
}

/// Puts text on the clipboard (Windows via PowerShell; no-op elsewhere). Returns false if unsupported.
pub fn copy_text(text: &str) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let script = format!("Set-Clipboard -Value {}", ps_quote(text));
        return Command::new("powershell")
            .args([
                "-NoProfile",
                "-NonInteractive",
                "-WindowStyle",
                "Hidden",
                "-EncodedCommand",
            ])
            .arg(encode_powershell(&script))
            .creation_flags(0x0800_0000)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .is_ok();
    }
    #[cfg(not(windows))]
    {
        let _ = text;
        false
    }
}

/// Opens a file with the system's default application (no shell involved).
pub fn open_path(path: &Path) {
    let prog = if cfg!(windows) {
        "explorer"
    } else {
        "xdg-open"
    };
    let _ = Command::new(prog)
        .arg(path)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn powershell_literals_and_autostart() {
        assert_eq!(ps_quote("it's"), "'it''s'");
        assert_eq!(ps_quote("a\u{7}b"), "'ab'");
        let on = autostart_args(true, Path::new(r"C:\Apps\cloudora.exe"));
        assert_eq!(on[0], "add");
        assert!(on.contains(&r#""C:\Apps\cloudora.exe""#.to_string()));
        assert_eq!(autostart_args(false, Path::new("x"))[0], "delete");
        assert!(http_get("http://insecure.example").is_none());
    }

    #[test]
    fn xml_and_ps_quotes_are_escaped() {
        let s = toast_script("A & <B>", "it's \"x\"");
        assert!(s.contains("A &amp; &lt;B&gt;"));
        assert!(s.contains("it&apos;s &quot;x&quot;"));
        // no raw single quote may remain inside the LoadXml literal
        let start = s.find("LoadXml('").unwrap() + 9;
        let end = s[start..].find("');").unwrap() + start;
        assert!(!s[start..end].replace("''", "").contains('\''));
    }

    #[test]
    fn control_chars_are_dropped_and_long_text_trimmed() {
        let s = toast_script("a\u{0}b\nc", &"x".repeat(500));
        assert!(s.contains("<text>abc</text>"));
        assert!(s.contains('…'));
    }

    #[test]
    fn encoded_command_is_utf16_base64() {
        // "A" in UTF-16LE is 41 00 -> base64 "QQA="
        assert_eq!(encode_powershell("A"), "QQA=");
    }
}
