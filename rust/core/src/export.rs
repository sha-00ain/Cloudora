//! Chat export formatting (JSON lines and a simple standalone HTML page).

use crate::json::Json;
use crate::model::{MediaKind, Message};
use crate::timefmt;

fn html_escape(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

fn media_label(m: &Message) -> &'static str {
    match m.media.kind {
        MediaKind::Photo => "[photo]",
        MediaKind::Video => "[video]",
        MediaKind::File => "[file]",
        MediaKind::Voice => "[voice message]",
        MediaKind::Sticker => "[sticker]",
        MediaKind::None => "",
    }
}

/// One JSON object per line (easy to stream and to process with other tools).
pub fn json_line(m: &Message, sender: &str) -> String {
    let mut o = std::collections::BTreeMap::new();
    o.insert("id".to_string(), Json::Int(m.id));
    o.insert("date".to_string(), Json::Int(m.date));
    o.insert("from".to_string(), Json::from(sender));
    o.insert("outgoing".to_string(), Json::Bool(m.outgoing));
    o.insert("text".to_string(), Json::from(m.text.as_str()));
    if m.media.kind != MediaKind::None {
        o.insert("media".to_string(), Json::from(media_label(m)));
        if !m.media.name.is_empty() {
            o.insert("file_name".to_string(), Json::from(m.media.name.as_str()));
        }
    }
    if m.reply_to != 0 {
        o.insert("reply_to".to_string(), Json::Int(m.reply_to));
    }
    Json::Obj(o).to_string()
}

pub fn html_header(title: &str) -> String {
    format!(
        "<!doctype html><html><head><meta charset=\"utf-8\"><title>{t}</title>\
<style>body{{font:15px system-ui,sans-serif;max-width:720px;margin:2em auto;padding:0 1em}}\
.m{{margin:.6em 0;padding:.5em .8em;border-radius:10px;background:#eef3f8}}\
.o{{background:#dff3d1}}.h{{color:#666;font-size:12px}}</style></head><body><h1>{t}</h1>\n",
        t = html_escape(title)
    )
}

pub fn html_row(m: &Message, sender: &str, off: i64) -> String {
    let (y, mo, d) = timefmt::civil_from_days((m.date + off).div_euclid(86_400));
    let when = format!("{y}-{mo:02}-{d:02} {}", timefmt::clock(m.date, off));
    let body = format!(
        "{} {}",
        media_label(m),
        html_escape(&m.text).replace('\n', "<br>")
    );
    format!(
        "<div class=\"m{}\"><div class=\"h\">{} &middot; {}</div>{}</div>\n",
        if m.outgoing { " o" } else { "" },
        html_escape(sender),
        when,
        body.trim()
    )
}

pub const HTML_FOOTER: &str = "</body></html>\n";

#[cfg(test)]
mod tests {
    use super::*;

    fn msg(text: &str) -> Message {
        Message {
            id: 5,
            date: 1_700_000_000,
            text: text.into(),
            ..Message::default()
        }
    }

    #[test]
    fn json_lines_escape_and_stay_single_line() {
        let l = json_line(&msg("a \"q\"\nb"), "Ada");
        assert!(!l.contains('\n'));
        assert!(l.contains(r#""text":"a \"q\"\nb""#) && l.contains(r#""from":"Ada""#));
    }

    #[test]
    fn html_is_escaped() {
        let r = html_row(&msg("<script>x</script> & y\nz"), "A<b>", 0);
        assert!(!r.contains("<script>") && r.contains("&lt;script&gt;") && r.contains("<br>"));
        assert!(r.contains("A&lt;b&gt;"));
        assert!(html_header("T & <U>").contains("T &amp; &lt;U&gt;"));
    }
}
