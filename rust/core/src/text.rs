//! Small text helpers: link extraction, mute words, UTF-16 slicing (Telegram entity offsets).

use crate::model::{Entity, EntityKind};

/// Substring by UTF-16 offset and length, the unit Telegram uses for entities.
pub fn utf16_slice(text: &str, offset: usize, len: usize) -> String {
    let units: Vec<u16> = text.encode_utf16().collect();
    let end = (offset + len).min(units.len());
    if offset >= end {
        return String::new();
    }
    String::from_utf16_lossy(&units[offset..end])
}

/// Every link in a message: explicit text links first, then bare URLs, without duplicates.
pub fn links(text: &str, entities: &[Entity]) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for e in entities {
        let url = match e.kind {
            EntityKind::TextUrl => e.url.clone(),
            EntityKind::Url => {
                let s = utf16_slice(text, e.offset, e.length);
                if s.contains("://") {
                    s
                } else {
                    format!("https://{s}")
                }
            }
            _ => continue,
        };
        if !url.is_empty() && !out.contains(&url) {
            out.push(url);
        }
    }
    out
}

/// Only web links are ever opened from a message.
pub fn is_safe_url(url: &str) -> bool {
    let u = url.trim().to_ascii_lowercase();
    (u.starts_with("https://") || u.starts_with("http://") || u.starts_with("tg://"))
        && !u.contains(['\n', '\r', '"', ' ', '<', '>', '^', '|', '`'])
}

/// True when any word of `words` (comma or newline separated, case-insensitive) occurs in `text`.
pub fn matches_words(words: &str, text: &str) -> bool {
    let hay = text.to_lowercase();
    words
        .split([',', '\n'])
        .map(|w| w.trim().to_lowercase())
        .any(|w| !w.is_empty() && hay.contains(&w))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ent(kind: EntityKind, offset: usize, length: usize, url: &str) -> Entity {
        Entity {
            kind,
            offset,
            length,
            url: url.into(),
        }
    }

    #[test]
    fn utf16_offsets_count_surrogates() {
        // "😀" is two UTF-16 units, so the link starts at 3.
        let t = "😀 example.com ok";
        assert_eq!(utf16_slice(t, 3, 11), "example.com");
        assert_eq!(utf16_slice(t, 99, 3), "");
    }

    #[test]
    fn links_are_collected_once() {
        let t = "see example.com and docs";
        let e = vec![
            ent(EntityKind::Url, 4, 11, ""),
            ent(EntityKind::TextUrl, 20, 4, "https://docs.rs"),
            ent(EntityKind::TextUrl, 20, 4, "https://docs.rs"),
            ent(EntityKind::Bold, 0, 3, ""),
        ];
        assert_eq!(links(t, &e), vec!["https://example.com", "https://docs.rs"]);
    }

    #[test]
    fn only_web_links_are_safe() {
        assert!(is_safe_url("https://t.me/x") && is_safe_url("tg://resolve?domain=a"));
        assert!(!is_safe_url("file:///c:/x") && !is_safe_url("javascript:alert(1)"));
        assert!(!is_safe_url("https://a.b/x y") && !is_safe_url("https://a.b/\"&calc"));
    }

    #[test]
    fn mute_words() {
        assert!(matches_words("spam, Promo\nsale", "Big PROMO today"));
        assert!(!matches_words("spam, ,", "hello"));
        assert!(!matches_words("", "anything"));
    }
}
