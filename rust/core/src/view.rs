//! Text the UI derives from the store (kept out of the UI so it is testable).

use crate::i18n::{tr, tr1, Key, Lang};
use crate::model::{Chat, ChatKind, Store};
use crate::timefmt::{civil_from_days, clock, short_time};

/// Header subtitle: "online" / "last seen 14:05" / "1,204 members".
pub fn chat_subtitle(store: &Store, chat: &Chat, lang: Lang, now: i64, offset: i64) -> String {
    match chat.kind {
        ChatKind::Private(uid) => match store.user_status(uid) {
            Some((true, _)) => tr(lang, Key::online).to_string(),
            Some((false, was)) if was > 0 => {
                tr1(lang, Key::last_seen, &short_time(was, now, offset))
            }
            _ => tr(lang, Key::offline).to_string(),
        },
        ChatKind::Basic(_) => store
            .member_count(chat.id)
            .map(|n| tr1(lang, Key::members, &group_digits(n)))
            .unwrap_or_default(),
        ChatKind::Super { channel, .. } => store
            .member_count(chat.id)
            .map(|n| {
                tr1(
                    lang,
                    if channel {
                        Key::subscribers
                    } else {
                        Key::members
                    },
                    &group_digits(n),
                )
            })
            .unwrap_or_default(),
        ChatKind::Other => String::new(),
    }
}

const MONTHS_EN: [&str; 12] = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
];
const MONTHS_BN: [&str; 12] = [
    "জানু",
    "ফেব",
    "মার্চ",
    "এপ্রি",
    "মে",
    "জুন",
    "জুলা",
    "আগ",
    "সেপ্টে",
    "অক্টো",
    "নভে",
    "ডিসে",
];

fn date_text(lang: Lang, date: i64, now: i64, offset: i64) -> String {
    let (dday, nday) = (
        (date + offset).div_euclid(86_400),
        (now + offset).div_euclid(86_400),
    );
    if dday == nday {
        return tr(lang, Key::today).to_string();
    }
    if dday == nday - 1 {
        return tr(lang, Key::yesterday).to_string();
    }
    let (y, m, d) = civil_from_days(dday);
    let (ny, _, _) = civil_from_days(nday);
    let month = match lang {
        Lang::En => MONTHS_EN[m as usize - 1],
        Lang::Bn => MONTHS_BN[m as usize - 1],
    };
    if y == ny {
        format!("{d} {month}")
    } else {
        format!("{d} {month} {y}")
    }
}

/// Day separator in a conversation: "Today", "Yesterday", "12 Mar".
pub fn day_label(lang: Lang, date: i64, now: i64, offset: i64) -> String {
    date_text(lang, date, now, offset)
}

/// Chat-list time: clock for today, otherwise the localized date.
pub fn list_time(lang: Lang, date: i64, now: i64, offset: i64) -> String {
    if date <= 0 {
        return String::new();
    }
    if (date + offset).div_euclid(86_400) == (now + offset).div_euclid(86_400) {
        return clock(date, offset);
    }
    date_text(lang, date, now, offset)
}

/// True when two timestamps fall on different local days.
pub fn different_day(a: i64, b: i64, offset: i64) -> bool {
    (a + offset).div_euclid(86_400) != (b + offset).div_euclid(86_400)
}

/// 1204 -> "1,204".
pub fn group_digits(n: i64) -> String {
    let s = n.abs().to_string();
    let mut out = String::new();
    for (i, c) in s.chars().enumerate() {
        if i > 0 && (s.len() - i).is_multiple_of(3) {
            out.push(',');
        }
        out.push(c);
    }
    if n < 0 {
        out.insert(0, '-');
    }
    out
}

/// "950", "1.2K", "3.4M" (view counters).
pub fn compact_count(n: i64) -> String {
    let n = n.max(0);
    let one = |v: f64, unit: &str| {
        let s = format!("{v:.1}");
        format!("{}{unit}", s.strip_suffix(".0").unwrap_or(&s))
    };
    match n {
        0..=999 => n.to_string(),
        1_000..=999_999 => one(n as f64 / 1_000.0, "K"),
        _ => one(n as f64 / 1_000_000.0, "M"),
    }
}

/// "1.4 MB", "820 KB".
pub fn file_size(bytes: i64) -> String {
    const KB: f64 = 1024.0;
    let b = bytes.max(0) as f64;
    if b < KB {
        format!("{bytes} B")
    } else if b < KB * KB {
        format!("{:.0} KB", b / KB)
    } else if b < KB * KB * KB {
        format!("{:.1} MB", b / (KB * KB))
    } else {
        format!("{:.1} GB", b / (KB * KB * KB))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::json::Json;

    fn chat_json(kind: &str) -> Json {
        Json::parse(&format!(
            r#"{{"@type":"updateNewChat","chat":{{"id":3,"title":"T","type":{kind},"positions":[{{"list":{{"@type":"chatListMain"}},"order":"5"}}]}}}}"#
        ))
        .unwrap()
    }

    #[test]
    fn subtitles() {
        let mut s = Store::new();
        s.apply(&chat_json(r#"{"@type":"chatTypePrivate","user_id":9}"#));
        let c = s.chat(3).unwrap().clone();
        assert_eq!(
            chat_subtitle(&s, &c, Lang::En, 1000, 0),
            "last seen recently"
        );
        s.apply(
            &Json::parse(
                r#"{"@type":"updateUserStatus","user_id":9,"status":{"@type":"userStatusOnline"}}"#,
            )
            .unwrap(),
        );
        assert_eq!(chat_subtitle(&s, &c, Lang::En, 1000, 0), "online");
        s.apply(&Json::parse(r#"{"@type":"updateUserStatus","user_id":9,"status":{"@type":"userStatusOffline","was_online":3600}}"#).unwrap());
        assert_eq!(chat_subtitle(&s, &c, Lang::En, 7200, 0), "last seen 01:00");

        let mut g = Store::new();
        g.apply(&chat_json(
            r#"{"@type":"chatTypeSupergroup","supergroup_id":1,"is_channel":true}"#,
        ));
        g.set_member_count(3, 1204);
        let c = g.chat(3).unwrap().clone();
        assert_eq!(chat_subtitle(&g, &c, Lang::En, 0, 0), "1,204 subscribers");
        assert_eq!(chat_subtitle(&g, &c, Lang::Bn, 0, 0), "1,204 জন সাবস্ক্রাইবার");
    }

    #[test]
    fn day_labels_and_list_times() {
        let now = 1_710_000_000; // 2024-03-09 16:00 UTC
        assert_eq!(day_label(Lang::En, now, now, 0), "Today");
        assert_eq!(day_label(Lang::Bn, now - 86_400, now, 0), "গতকাল");
        assert_eq!(day_label(Lang::En, now - 5 * 86_400, now, 0), "4 Mar");
        assert_eq!(
            day_label(Lang::Bn, now - 400 * 86_400, now, 0),
            "3 ফেব 2023"
        );
        assert_eq!(list_time(Lang::En, now - 3600, now, 0), "15:00");
        assert_eq!(list_time(Lang::En, 0, now, 0), "");
        assert!(different_day(now, now - 86_400, 0));
        assert!(!different_day(now, now - 60, 0));
    }

    #[test]
    fn compact_counts() {
        assert_eq!(compact_count(950), "950");
        assert_eq!(compact_count(1_200), "1.2K");
        assert_eq!(compact_count(2_000), "2K");
        assert_eq!(compact_count(3_400_000), "3.4M");
    }

    #[test]
    fn digits_and_sizes() {
        assert_eq!(group_digits(0), "0");
        assert_eq!(group_digits(999), "999");
        assert_eq!(group_digits(1000), "1,000");
        assert_eq!(group_digits(1234567), "1,234,567");
        assert_eq!(file_size(512), "512 B");
        assert_eq!(file_size(2048), "2 KB");
        assert_eq!(file_size(1_572_864), "1.5 MB");
    }
}
