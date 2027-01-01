//! Colour themes. Two follow Telegram Desktop's default Day/Night look; five
//! are Cloudora's own. Contrast of every text/background pair is unit-tested.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Theme {
    pub id: &'static str,
    pub name: &'static str,
    pub dark: bool,
    pub bg: u32,
    pub chat_bg: u32,
    pub header_bg: u32,
    pub text: u32,
    pub subtle: u32,
    pub accent: u32,
    pub accent_text: u32,
    pub sel_bg: u32,
    pub sel_text: u32,
    pub hover: u32,
    pub bubble_in: u32,
    pub bubble_in_text: u32,
    pub bubble_out: u32,
    pub bubble_out_text: u32,
    pub divider: u32,
    pub input_bg: u32,
    pub badge_muted: u32,
    pub danger: u32,
}

pub const DEFAULT_THEME: &str = "day";

pub const THEMES: [Theme; 7] = [
    Theme {
        id: "day",
        name: "Telegram Day",
        dark: false,
        bg: 0xffffff,
        chat_bg: 0xdfe7ee,
        header_bg: 0xffffff,
        text: 0x000000,
        subtle: 0x5f6f7f,
        accent: 0x2b7bb9,
        accent_text: 0xffffff,
        sel_bg: 0x2b7bb9,
        sel_text: 0xffffff,
        hover: 0xf1f3f5,
        bubble_in: 0xffffff,
        bubble_in_text: 0x000000,
        bubble_out: 0xeeffde,
        bubble_out_text: 0x000000,
        divider: 0xe1e5e9,
        input_bg: 0xffffff,
        badge_muted: 0x6f7f8e,
        danger: 0xc62828,
    },
    Theme {
        id: "night",
        name: "Telegram Night",
        dark: true,
        bg: 0x17212b,
        chat_bg: 0x0e1621,
        header_bg: 0x17212b,
        text: 0xf5f5f5,
        subtle: 0x8fa1b2,
        accent: 0x6ab3f3,
        accent_text: 0x0e1621,
        sel_bg: 0x2b5278,
        sel_text: 0xffffff,
        hover: 0x202b36,
        bubble_in: 0x182533,
        bubble_in_text: 0xf5f5f5,
        bubble_out: 0x2b5278,
        bubble_out_text: 0xffffff,
        divider: 0x0e1621,
        input_bg: 0x17212b,
        badge_muted: 0x5b6b7b,
        danger: 0xff7a7a,
    },
    Theme {
        id: "aurora",
        name: "Aurora",
        dark: true,
        bg: 0x1b1730,
        chat_bg: 0x120f23,
        header_bg: 0x1b1730,
        text: 0xf1edff,
        subtle: 0xa59fc7,
        accent: 0x9b7bff,
        accent_text: 0x120f23,
        sel_bg: 0x4a3a8f,
        sel_text: 0xffffff,
        hover: 0x251f42,
        bubble_in: 0x241f3f,
        bubble_in_text: 0xf1edff,
        bubble_out: 0x5a46b5,
        bubble_out_text: 0xffffff,
        divider: 0x2f2858,
        input_bg: 0x1b1730,
        badge_muted: 0x6d6590,
        danger: 0xff8a9b,
    },
    Theme {
        id: "ocean",
        name: "Ocean",
        dark: false,
        bg: 0xf7fcfd,
        chat_bg: 0xd5ecf0,
        header_bg: 0xf7fcfd,
        text: 0x0b2a33,
        subtle: 0x4f7480,
        accent: 0x00798c,
        accent_text: 0xffffff,
        sel_bg: 0x00798c,
        sel_text: 0xffffff,
        hover: 0xe6f3f6,
        bubble_in: 0xffffff,
        bubble_in_text: 0x0b2a33,
        bubble_out: 0xb8e6ee,
        bubble_out_text: 0x072028,
        divider: 0xd3e6ea,
        input_bg: 0xffffff,
        badge_muted: 0x5d8591,
        danger: 0xb3261e,
    },
    Theme {
        id: "forest",
        name: "Forest",
        dark: true,
        bg: 0x15221b,
        chat_bg: 0x0d1812,
        header_bg: 0x15221b,
        text: 0xe9f5ec,
        subtle: 0x8fae9a,
        accent: 0x5fcf8a,
        accent_text: 0x0d1812,
        sel_bg: 0x2c6b46,
        sel_text: 0xffffff,
        hover: 0x1c2e24,
        bubble_in: 0x1b2d23,
        bubble_in_text: 0xe9f5ec,
        bubble_out: 0x245a3a,
        bubble_out_text: 0xffffff,
        divider: 0x24382d,
        input_bg: 0x15221b,
        badge_muted: 0x58745f,
        danger: 0xff8a80,
    },
    Theme {
        id: "sunset",
        name: "Sunset",
        dark: false,
        bg: 0xfffaf5,
        chat_bg: 0xf6e3d3,
        header_bg: 0xfffaf5,
        text: 0x2b1810,
        subtle: 0x86624f,
        accent: 0xb4430c,
        accent_text: 0xffffff,
        sel_bg: 0xb4430c,
        sel_text: 0xffffff,
        hover: 0xfbeee3,
        bubble_in: 0xffffff,
        bubble_in_text: 0x2b1810,
        bubble_out: 0xffd9bd,
        bubble_out_text: 0x2b1810,
        divider: 0xf0dccb,
        input_bg: 0xffffff,
        badge_muted: 0x96755f,
        danger: 0xb3261e,
    },
    Theme {
        id: "graphite",
        name: "Graphite",
        dark: true,
        bg: 0x000000,
        chat_bg: 0x000000,
        header_bg: 0x0b0b0b,
        text: 0xededed,
        subtle: 0x9a9a9a,
        accent: 0xe0e0e0,
        accent_text: 0x000000,
        sel_bg: 0x2e2e2e,
        sel_text: 0xffffff,
        hover: 0x161616,
        bubble_in: 0x1a1a1a,
        bubble_in_text: 0xededed,
        bubble_out: 0x3a3a3a,
        bubble_out_text: 0xffffff,
        divider: 0x222222,
        input_bg: 0x0b0b0b,
        badge_muted: 0x666666,
        danger: 0xff8a80,
    },
];

/// Parses `#RRGGBB` / `RRGGBB`.
pub fn parse_hex(s: &str) -> Option<u32> {
    let s = s.trim().trim_start_matches('#');
    if s.len() == 6 {
        u32::from_str_radix(s, 16).ok()
    } else {
        None
    }
}

/// `base` with the user's own accent colour; text on the accent is black or white, whichever reads better.
pub fn with_accent(base: &Theme, accent: u32) -> Theme {
    let on = if contrast(accent, 0xffffff) >= contrast(accent, 0x000000) {
        0xffffff
    } else {
        0x000000
    };
    Theme {
        accent,
        accent_text: on,
        sel_bg: accent,
        sel_text: on,
        bubble_out: accent,
        bubble_out_text: on,
        ..*base
    }
}

pub fn find(id: &str) -> &'static Theme {
    THEMES.iter().find(|t| t.id == id).unwrap_or(&THEMES[0])
}

/// WCAG relative luminance contrast ratio (1.0 ..= 21.0).
pub fn contrast(a: u32, b: u32) -> f64 {
    fn lum(c: u32) -> f64 {
        let ch = |s: u32| {
            let v = s as f64 / 255.0;
            if v <= 0.03928 {
                v / 12.92
            } else {
                ((v + 0.055) / 1.055).powf(2.4)
            }
        };
        0.2126 * ch(c >> 16 & 255) + 0.7152 * ch(c >> 8 & 255) + 0.0722 * ch(c & 255)
    }
    let (x, y) = (lum(a), lum(b));
    let (hi, lo) = if x > y { (x, y) } else { (y, x) };
    (hi + 0.05) / (lo + 0.05)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn custom_accent_keeps_text_readable() {
        assert_eq!(parse_hex("#3390ec"), Some(0x3390ec));
        assert_eq!(parse_hex("zz"), None);
        for c in [
            0x000000, 0xffffff, 0x3390ec, 0xff0000, 0x00ff00, 0x777777, 0xffff00,
        ] {
            for base in &THEMES {
                let t = with_accent(base, c);
                assert!(contrast(t.accent, t.accent_text) >= 4.5, "{c:06x}");
                assert!(contrast(t.bubble_out, t.bubble_out_text) >= 4.5);
            }
        }
    }

    #[test]
    fn ids_unique_and_default_exists() {
        for (i, a) in THEMES.iter().enumerate() {
            for b in &THEMES[i + 1..] {
                assert_ne!(a.id, b.id);
                assert_ne!(a.name, b.name);
            }
        }
        assert_eq!(find(DEFAULT_THEME).id, "day");
        assert_eq!(find("nope").id, "day");
    }

    #[test]
    fn all_text_pairs_are_readable() {
        for t in &THEMES {
            let pairs = [
                ("text/bg", t.text, t.bg, 7.0),
                ("text/chat_bg", t.text, t.chat_bg, 4.5),
                ("text/header", t.text, t.header_bg, 7.0),
                ("text/hover", t.text, t.hover, 7.0),
                ("subtle/bg", t.subtle, t.bg, 4.5),
                ("in", t.bubble_in_text, t.bubble_in, 7.0),
                ("out", t.bubble_out_text, t.bubble_out, 7.0),
                ("sel", t.sel_text, t.sel_bg, 4.5),
                ("accent_text", t.accent_text, t.accent, 4.5),
                ("accent/bg", t.accent, t.bg, 3.0),
                ("danger/bg", t.danger, t.bg, 3.0),
                ("badge", 0xffffff, t.badge_muted, 3.0),
            ];
            let bad: Vec<String> = pairs
                .iter()
                .filter(|(_, fg, bg, min)| contrast(*fg, *bg) < *min)
                .map(|(n, fg, bg, min)| format!("{n}: {:.2} < {min}", contrast(*fg, *bg)))
                .collect();
            assert!(bad.is_empty(), "{}: {bad:?}", t.id);
            // Dark flag must match the actual background.
            assert_eq!(
                t.dark,
                contrast(t.bg, 0x000000) < contrast(t.bg, 0xffffff),
                "{}",
                t.id
            );
        }
    }

    #[test]
    fn own_themes_are_visually_distinct() {
        for (i, a) in THEMES.iter().enumerate() {
            for b in &THEMES[i + 1..] {
                assert!(a.accent != b.accent || a.bg != b.bg, "{} vs {}", a.id, b.id);
            }
        }
    }
}
