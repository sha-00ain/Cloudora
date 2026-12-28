//! Small persisted preferences (`settings.ini`, one `key=value` per line).

use crate::i18n::Lang;
use crate::theme::DEFAULT_THEME;
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Settings {
    pub theme: String,
    pub lang: Lang,
    pub notifications: bool,
    pub enter_to_send: bool,
}

impl Settings {
    pub fn defaults() -> Settings {
        Settings {
            theme: DEFAULT_THEME.into(),
            lang: Lang::system(),
            notifications: true,
            enter_to_send: true,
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
                "lang" => s.lang = Lang::from_code(v),
                "notifications" => s.notifications = v == "1",
                "enter_to_send" => s.enter_to_send = v == "1",
                _ => {}
            }
        }
        s
    }

    pub fn serialize(&self) -> String {
        format!(
            "theme={}\nlang={}\nnotifications={}\nenter_to_send={}\n",
            self.theme,
            self.lang.code(),
            self.notifications as u8,
            self.enter_to_send as u8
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
            lang: Lang::Bn,
            notifications: false,
            enter_to_send: false,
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
