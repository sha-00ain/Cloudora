//! Small persisted preferences (`settings.ini`, one `key=value` per line).

use crate::i18n::Lang;
use crate::theme::DEFAULT_THEME;
use std::fs;
use std::path::{Path, PathBuf};

/// `|`-separated list stored on one line; `%`, `|` and newlines are escaped.
fn encode_list(items: &[String]) -> String {
    items
        .iter()
        .map(|i| {
            i.replace('%', "%25")
                .replace('|', "%7C")
                .replace('\n', "%0A")
        })
        .collect::<Vec<_>>()
        .join("|")
}

fn decode_list(v: &str) -> Vec<String> {
    v.split('|')
        .filter(|p| !p.is_empty())
        .map(|p| {
            p.replace("%0A", "\n")
                .replace("%7C", "|")
                .replace("%25", "%")
        })
        .collect()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Settings {
    pub theme: String,
    /// Own accent colour `0xRRGGBB`; 0 = the theme's own.
    pub accent: u32,
    pub lang: Lang,
    pub notifications: bool,
    pub enter_to_send: bool,
    /// Tell the sender we read their messages (off = read quietly, mark manually).
    pub read_receipts: bool,
    /// Android: keep a foreground service so messages keep arriving.
    pub background: bool,
    /// Text size in percent (80..=140).
    pub font_percent: u32,
    /// Denser chat list.
    pub compact: bool,
    /// Comma/newline separated words; notifications containing one are not shown.
    pub mute_words: String,
    /// Canned replies offered next to the composer.
    pub quick_replies: Vec<String>,
    /// Windows: start with the user's session.
    pub autostart: bool,
    /// Photos download only when tapped (saves mobile data and disk).
    pub data_saver: bool,
    /// Hide the stories row above the chat list.
    pub hide_stories: bool,
    /// Windows: start minimised to the tray.
    pub start_hidden: bool,
    /// App lock (PIN): random salt and stretched hash; both empty = no lock.
    pub lock_salt: String,
    pub lock_hash: String,
    /// Ask GitHub for a newer release at start.
    pub check_updates: bool,
}

impl Settings {
    pub fn defaults() -> Settings {
        Settings {
            theme: DEFAULT_THEME.into(),
            accent: 0,
            lang: Lang::system(),
            notifications: true,
            enter_to_send: true,
            read_receipts: true,
            background: false,
            font_percent: 100,
            compact: false,
            mute_words: String::new(),
            quick_replies: Vec::new(),
            autostart: false,
            data_saver: false,
            hide_stories: false,
            start_hidden: false,
            lock_salt: String::new(),
            lock_hash: String::new(),
            check_updates: true,
        }
    }

    pub fn parse(text: &str) -> Settings {
        let mut s = Settings::defaults();
        for line in text.lines() {
            let Some((k, v)) = line.split_once('=') else {
                continue;
            };
            let v = v.trim();
            match k.trim() {
                "theme" => s.theme = v.to_string(),
                "accent" => s.accent = crate::theme::parse_hex(v).unwrap_or(0),
                "lang" => s.lang = Lang::from_code(v),
                "notifications" => s.notifications = v == "1",
                "enter_to_send" => s.enter_to_send = v == "1",
                "read_receipts" => s.read_receipts = v != "0",
                "background" => s.background = v == "1",
                "font_percent" => {
                    s.font_percent = v.parse::<u32>().unwrap_or(100).clamp(80, 140);
                }
                "compact" => s.compact = v == "1",
                "mute_words" => s.mute_words = decode_list(v).join(","),
                "quick_replies" => s.quick_replies = decode_list(v),
                "autostart" => s.autostart = v == "1",
                "data_saver" => s.data_saver = v == "1",
                "hide_stories" => s.hide_stories = v == "1",
                "start_hidden" => s.start_hidden = v == "1",
                "lock_salt" => s.lock_salt = v.chars().filter(char::is_ascii_hexdigit).collect(),
                "lock_hash" => s.lock_hash = v.chars().filter(char::is_ascii_hexdigit).collect(),
                "check_updates" => s.check_updates = v != "0",
                _ => {}
            }
        }
        s
    }

    pub fn serialize(&self) -> String {
        format!(
            "theme={}\naccent={:06x}\nlang={}\nnotifications={}\nenter_to_send={}\nread_receipts={}\nbackground={}\nfont_percent={}\ncompact={}\nmute_words={}\nquick_replies={}\nautostart={}\ndata_saver={}\nhide_stories={}\nstart_hidden={}\nlock_salt={}\nlock_hash={}\ncheck_updates={}\n",
            self.theme,
            self.accent,
            self.lang.code(),
            self.notifications as u8,
            self.enter_to_send as u8,
            self.read_receipts as u8,
            self.background as u8,
            self.font_percent,
            self.compact as u8,
            encode_list(&[self.mute_words.replace('\n', ",")]),
            encode_list(&self.quick_replies),
            self.autostart as u8,
            self.data_saver as u8,
            self.hide_stories as u8,
            self.start_hidden as u8,
            self.lock_salt,
            self.lock_hash,
            self.check_updates as u8
        )
    }

    fn path(dir: &Path) -> PathBuf {
        dir.join("settings.ini")
    }

    pub fn load(dir: &Path) -> Settings {
        fs::read_to_string(Self::path(dir))
            .map(|t| Settings::parse(&t))
            .unwrap_or_else(|_| Settings::defaults())
    }

    pub fn save(&self, dir: &Path) {
        let _ = fs::create_dir_all(dir);
        let _ = fs::write(Self::path(dir), self.serialize());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_and_tolerance() {
        let s = Settings {
            theme: "forest".into(),
            accent: 0x3390ec,
            lang: Lang::Bn,
            notifications: false,
            enter_to_send: false,
            read_receipts: false,
            background: true,
            font_percent: 120,
            compact: true,
            mute_words: "spam,promo".into(),
            quick_replies: vec!["On my way".into(), "a|b\nc 100%".into()],
            autostart: true,
            data_saver: true,
            hide_stories: true,
            start_hidden: true,
            lock_salt: "0a1b".into(),
            lock_hash: "ff00".into(),
            check_updates: false,
        };
        assert_eq!(Settings::parse(&s.serialize()), s);
        let odd = Settings::parse("garbage\nunknown=1\ntheme = night \n");
        assert_eq!(odd.theme, "night");
        assert!(odd.notifications);
    }

    #[test]
    fn missing_file_gives_defaults() {
        let d = std::env::temp_dir().join(format!("cloudora-set-{}", std::process::id()));
        assert_eq!(Settings::load(&d).theme, DEFAULT_THEME);
        let mut s = Settings::defaults();
        s.theme = "ocean".into();
        s.save(&d);
        assert_eq!(Settings::load(&d).theme, "ocean");
        let _ = fs::remove_dir_all(d);
    }
}
