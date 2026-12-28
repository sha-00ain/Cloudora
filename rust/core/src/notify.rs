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
