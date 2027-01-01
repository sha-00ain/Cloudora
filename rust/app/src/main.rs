// No console window in release builds on Windows.
#![cfg_attr(all(not(debug_assertions), windows), windows_subsystem = "windows")]

use cloudora_core::accounts;
use cloudora_core::applock;
use cloudora_core::auth::AuthState;
use cloudora_core::config::{default_data_dir, random_hex, Config};
use cloudora_core::emoji;
use cloudora_core::i18n::{tr, tr1, Key, Lang};
use cloudora_core::model::{Audience, ChatKind, Connection, MediaKind, Message};
use cloudora_core::modules;
use cloudora_core::notify;
use cloudora_core::qr;
use cloudora_core::session::{Event, Session};
use cloudora_core::settings::Settings;
use cloudora_core::text as ctext;
use cloudora_core::theme::{self, Theme as CoreTheme};
use cloudora_core::timefmt::{local_offset, now_unix};
use cloudora_core::transport::TdJson;
use cloudora_core::update;
use cloudora_core::view;
use slint::{
    Color, ComponentHandle, Image, ModelRc, Rgba8Pixel, SharedPixelBuffer, SharedString, VecModel,
};
use std::cell::RefCell;
use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;

slint::include_modules!();

mod anim;
#[cfg(feature = "mf")]
mod mf;
mod tray;
mod voice;

/// Decoded photos kept in memory. Small on purpose: each is a few MB of pixels.
const PHOTO_CACHE: usize = 8;
const AVATAR_CACHE: usize = 150;

/// UI-thread state. Callbacks and `upgrade_in_event_loop` closures all run on
/// the UI thread, so a thread-local is enough (no locks).
struct State {
    settings: Settings,
    data_dir: std::path::PathBuf,
    chat_query: String,
    msg_query: String,
    avatars: HashMap<String, Image>,
    photos: Vec<(String, Image)>,
    archived: bool,
    /// Message / chat the open sheet acts on.
    target_msg: i64,
    target_chat: i64,
    reply_to: i64,
    editing: i64,
    drafts: HashMap<i64, String>,
    /// (chat, oldest message id) after the last refresh, to spot older pages.
    last_oldest: (i64, i64),
    /// Which account sheet is open (0 none, 1 privacy, 2 sessions, 3 blocked), to redraw it on updates.
    sheet_kind: u8,
    /// Selected chat folder (0 = all chats).
    folder: i64,
    /// What the open text prompt is for.
    prompt_action: String,
    emoji_cat: usize,
    pending_group_title: String,
    /// Messages picked with "Select" (right-click menu) for bulk delete / forward.
    selected: Vec<i64>,
    /// Active account (0 = main) and the voice message being recorded.
    account: u32,
    recording: Option<voice::Recording>,
}

thread_local! {
    static STATE: RefCell<Option<State>> = const { RefCell::new(None) };
}

fn with_state<R>(f: impl FnOnce(&mut State) -> R) -> R {
    STATE.with(|s| f(s.borrow_mut().as_mut().expect("state initialised in main")))
}

fn lang() -> Lang {
    with_state(|s| s.settings.lang)
}

fn credentials() -> Option<(i64, String)> {
    // Release builds carry the obfuscated blob (see core/src/creds.rs); plain variables are for development.
    if let Some(blob) = option_env!("CLOUDORA_OBF") {
        if let Some(c) = cloudora_core::creds::decode(blob) {
            return Some(c);
        }
    }
    let id = option_env!("CLOUDORA_API_ID")
        .map(String::from)
        .or_else(|| std::env::var("CLOUDORA_API_ID").ok())?;
    let hash = option_env!("CLOUDORA_API_HASH")
        .map(String::from)
        .or_else(|| std::env::var("CLOUDORA_API_HASH").ok())?;
    Some((id.trim().parse().ok()?, hash.trim().to_string()))
}

fn td_library_path() -> String {
    let name = if cfg!(windows) {
        "tdjson.dll"
    } else {
        "libtdjson.so"
    };
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            let p = dir.join(name);
            if p.exists() {
                return p.to_string_lossy().into_owned();
            }
        }
    }
    name.to_string()
}

fn color(v: u32) -> Color {
    Color::from_rgb_u8((v >> 16) as u8, (v >> 8) as u8, v as u8)
}

/// Starts the chosen account in a fresh process and quits this one (one TDLib instance at a time).
fn switch_account(id: u32) {
    let cur = with_state(|st| st.account);
    if id == cur {
        return;
    }
    if let Ok(exe) = std::env::current_exe() {
        if std::process::Command::new(exe)
            .arg(format!("--account={id}"))
            .spawn()
            .is_ok()
        {
            let _ = slint::quit_event_loop();
        }
    }
}

/// Lists the add-ons published in the repository manifest (fetched off the UI thread).
fn show_modules(ui: &MainWindow) {
    let weak = ui.as_weak();
    let base = with_state(|st| st.data_dir.clone());
    std::thread::spawn(move || {
        let list = notify::http_get(modules::MANIFEST_URL)
            .map(|t| modules::parse_manifest(&t))
            .unwrap_or_default();
        let _ = weak.upgrade_in_event_loop(move |ui| {
            let l = lang();
            if list.is_empty() {
                ui.set_toast(tr(l, Key::module_none).into());
                return;
            }
            let items: Vec<_> = list
                .iter()
                .map(|m| {
                    if modules::installed(&base, m).is_some() {
                        item(&tr1(l, Key::module_installed, &m.name), "modok")
                    } else {
                        item(
                            &format!(
                                "{} ({} KB)",
                                tr1(l, Key::module_download, &m.name),
                                m.size_kb
                            ),
                            &format!("mod:{}", m.id),
                        )
                    }
                })
                .collect();
            show_sheet(&ui, tr(l, Key::modules), items);
        });
    });
}

/// Downloads, verifies and unpacks one add-on, then reports the result.
fn install_module(ui: &MainWindow, id: &str) {
    let weak = ui.as_weak();
    let base = with_state(|st| st.data_dir.clone());
    let id = id.to_string();
    ui.set_toast(tr(lang(), Key::module_busy).into());
    std::thread::spawn(move || {
        let found = notify::http_get(modules::MANIFEST_URL)
            .map(|t| modules::parse_manifest(&t))
            .and_then(|l| l.into_iter().find(|m| m.id == id));
        let ok = found.is_some_and(|m| modules::install(&base, &m).is_ok());
        let _ = weak.upgrade_in_event_loop(move |ui| {
            let l = lang();
            ui.set_toast(tr(l, if ok { Key::done } else { Key::module_failed }).into());
        });
    });
}

fn current_theme(s: &Settings) -> CoreTheme {
    let base = theme::find(&s.theme);
    if s.accent != 0 {
        theme::with_accent(base, s.accent)
    } else {
        *base
    }
}

fn apply_theme(ui: &MainWindow, t: &CoreTheme) {
    let g = ui.global::<Theme>();
    g.set_dark(t.dark);
    g.set_bg(color(t.bg));
    g.set_chat_bg(color(t.chat_bg));
    g.set_header_bg(color(t.header_bg));
    g.set_text(color(t.text));
    g.set_subtle(color(t.subtle));
    g.set_accent(color(t.accent));
    g.set_accent_text(color(t.accent_text));
    g.set_sel_bg(color(t.sel_bg));
    g.set_sel_text(color(t.sel_text));
    g.set_hover(color(t.hover));
    g.set_bubble_in(color(t.bubble_in));
    g.set_bubble_in_text(color(t.bubble_in_text));
    g.set_bubble_out(color(t.bubble_out));
    g.set_bubble_out_text(color(t.bubble_out_text));
    g.set_divider(color(t.divider));
    g.set_input_bg(color(t.input_bg));
    g.set_badge_muted(color(t.badge_muted));
    g.set_danger(color(t.danger));
    let rows: Vec<ThemeRow> = theme::THEMES
        .iter()
        .map(|x| ThemeRow {
            id: x.id.into(),
            name: x.name.into(),
            c1: color(x.bg),
            c2: color(x.accent),
            selected: x.id == t.id,
        })
        .collect();
    ui.set_themes(ModelRc::new(VecModel::from(rows)));
}

macro_rules! set_strings {
    ($g:expr, $l:expr; $($setter:ident = $key:ident),* $(,)?) => {
        $( $g.$setter(tr($l, Key::$key).into()); )*
    };
}

fn apply_strings(ui: &MainWindow, l: Lang) {
    let g = ui.global::<T>();
    set_strings!(g, l;
        set_starting = starting,
        set_phone_title = phone_title,
        set_phone_sub = phone_sub,
        set_next = next,
        set_code_title = code_title,
        set_code_hint = code_hint,
        set_sign_in = sign_in,
        set_password_title = password_title,
        set_password_hint = password_hint,
        set_use_qr = use_qr,
        set_use_phone = use_phone,
        set_qr_title = qr_title,
        set_qr_sub = qr_sub,
        set_chats = chats,
        set_search = search,
        set_search_in_chat = search_in_chat,
        set_nothing_found = nothing_found,
        set_no_chats = no_chats,
        set_select_chat = select_chat,
        set_message = message,
        set_send = send,
        set_attach_photo = attach_photo,
        set_attach_file = attach_file,
        set_open = open,
        set_close = close,
        set_info = info,
        set_settings = settings,
        set_log_out = log_out,
        set_theme = theme,
        set_language = language,
        set_notifications = notifications,
        set_enter_to_send = enter_to_send,
        set_bio = bio,
        set_description = description,
        set_username = username,
        set_phone = phone,
        set_voice_message = voice_message,
        set_reply = reply,
        set_edit = edit,
        set_delete = delete,
        set_delete_confirm = delete_confirm,
        set_delete_for_all = delete_for_all,
        set_forward = forward,
        set_forward_to = forward_to,
        set_forwarded = forwarded,
        set_copy = copy,
        set_edited = edited,
        set_editing = editing,
        set_cancel = cancel,
        set_pin = pin,
        set_unpin = unpin,
        set_mute = mute,
        set_unmute = unmute,
        set_archive = archive,
        set_unarchive = unarchive,
        set_archived_chats = archived_chats,
        set_mark_unread = mark_unread,
        set_new_chat = new_chat,
        set_no_contacts = no_contacts,
        set_my_profile = my_profile,
        set_more_settings = more_settings,
        set_ok = ok,
        set_enter_pin = enter_pin,
        set_saved_messages = saved_messages,
        set_forward_no_author = forward_no_author,
        set_all_chats = all_chats,
        set_send_silent = send_silent,
        set_font_size = font_size,
        set_compact_list = compact_list,
        set_connecting = connecting,
        set_waiting_network = waiting_network,
        set_updating = updating,
        set_privacy_security = privacy_security,
        set_last_seen_priv = last_seen_priv,
        set_photo_priv = photo_priv,
        set_calls_priv = calls_priv,
        set_forwards_priv = forwards_priv,
        set_everybody = everybody,
        set_my_contacts = my_contacts,
        set_nobody = nobody,
        set_sessions = sessions,
        set_this_device = this_device,
        set_end_session = end_session,
        set_end_other_sessions = end_other_sessions,
        set_blocked_users = blocked_users,
        set_unblock = unblock,
        set_no_blocked = no_blocked,
        set_storage = storage,
        set_clear_cache = clear_cache,
        set_read_receipts = read_receipts,
        set_mark_read_now = mark_read_now,
        set_views = views,
        set_poll = poll,
        set_poll_closed = poll_closed,
        set_voice_play = voice_play,
    );
    ui.set_lang(l.code().into());
}

/// Decodes and shrinks an image so at most `max` pixels per side stay in RAM.
fn load_image(path: &str, max: u32) -> Option<Image> {
    let img = image::open(path).ok()?;
    let img = if img.width() > max || img.height() > max {
        img.thumbnail(max, max)
    } else {
        img
    };
    let rgba = img.to_rgba8();
    let mut buf = SharedPixelBuffer::<Rgba8Pixel>::new(rgba.width(), rgba.height());
    buf.make_mut_bytes().copy_from_slice(rgba.as_raw());
    Some(Image::from_rgba8(buf))
}

fn avatar_image(path: &str) -> Option<Image> {
    if path.is_empty() {
        return None;
    }
    with_state(|s| {
        if let Some(i) = s.avatars.get(path) {
            return Some(i.clone());
        }
        let img = load_image(path, 128)?;
        if s.avatars.len() >= AVATAR_CACHE {
            s.avatars.clear();
        }
        s.avatars.insert(path.to_string(), img.clone());
        Some(img)
    })
}

fn photo_image(path: &str) -> Option<Image> {
    if path.is_empty() {
        return None;
    }
    with_state(|s| {
        if let Some(pos) = s.photos.iter().position(|(p, _)| p == path) {
            return Some(s.photos[pos].1.clone());
        }
        let img = load_image(path, 640)?;
        if s.photos.len() >= PHOTO_CACHE {
            s.photos.remove(0);
        }
        s.photos.push((path.to_string(), img.clone()));
        Some(img)
    })
}

fn initial(title: &str) -> SharedString {
    title
        .chars()
        .next()
        .map(|c| c.to_uppercase().to_string())
        .unwrap_or_default()
        .into()
}

fn refresh_chats(ui: &MainWindow, s: &Session) {
    let (l, query, archived, folder) = with_state(|st| {
        (
            st.settings.lang,
            st.chat_query.clone(),
            st.archived,
            st.folder,
        )
    });
    let folder_rows: Vec<FolderRow> = s.with_store(|st| {
        st.folders()
            .iter()
            .map(|(id, name)| FolderRow {
                id: id.to_string().into(),
                name: name.as_str().into(),
                selected: *id == folder,
            })
            .collect()
    });
    ui.set_folders(ModelRc::new(VecModel::from(folder_rows)));
    let hide_stories = with_state(|st| st.settings.hide_stories);
    let story_rows: Vec<FolderRow> = s.with_store(|st| {
        st.stories()
            .iter()
            .filter(|_| !hide_stories)
            .take(30)
            .map(|sc| FolderRow {
                id: sc.chat_id.to_string().into(),
                name: st
                    .chat(sc.chat_id)
                    .map(|c| c.title.as_str())
                    .unwrap_or("?")
                    .into(),
                selected: sc.unread(),
            })
            .collect()
    });
    ui.set_stories(ModelRc::new(VecModel::from(story_rows)));
    ui.set_folder_all(folder == 0);
    let (now, off) = (now_unix(), local_offset(now_unix()));
    let rows: Vec<ChatRow> = s.with_store(|st| {
        let list = if folder != 0 && !archived {
            st.chat_list_folder(folder, &query)
        } else {
            st.search_chats_in(archived, &query)
        };
        list.into_iter()
            .map(|c| {
                let avatar = avatar_image(&st.avatar_path(c));
                ChatRow {
                    id: c.id.to_string().into(),
                    title: c.title.as_str().into(),
                    preview: c.last_text.as_str().into(),
                    time: view::list_time(l, c.last_date, now, off).into(),
                    unread: if c.unread > 0 {
                        c.unread.to_string().into()
                    } else {
                        SharedString::new()
                    },
                    muted: c.muted,
                    pinned: c.pinned,
                    initial: initial(&c.title),
                    has_avatar: avatar.is_some(),
                    avatar: avatar.unwrap_or_default(),
                }
            })
            .collect()
    });
    ui.set_chats(ModelRc::new(VecModel::from(rows)));
}

fn message_row(
    st: &cloudora_core::model::Store,
    m: &Message,
    l: Lang,
    off: i64,
    active: &[String],
) -> MsgRow {
    let kind = match m.media.kind {
        MediaKind::None => 0,
        MediaKind::Photo => 1,
        MediaKind::Video => 2,
        MediaKind::File => 3,
        MediaKind::Voice => 4,
        MediaKind::Sticker => 5,
    };
    let path = st.media_path(&m.media);
    let playable = m.media.animated && m.media.anim.playable(anim::video_supported());
    let kind = if playable && m.media.kind == MediaKind::Video {
        1
    } else {
        kind
    };
    let img = if playable {
        anim::image(&m.id.to_string(), &path, active)
    } else if m.media.kind == MediaKind::Photo
        || (m.media.kind == MediaKind::Sticker && !m.media.animated)
    {
        photo_image(&path)
    } else {
        None
    };
    let (poll_q, poll_meta, poll_opts) = match &m.poll {
        Some(p) => {
            let show = p.options.iter().any(|o| o.chosen) || p.closed;
            let opts: Vec<PollOptRow> = p
                .options
                .iter()
                .enumerate()
                .map(|(i, o)| PollOptRow {
                    label: if show {
                        format!(
                            "{}{}  {}%",
                            if o.chosen { "✔ " } else { "" },
                            o.text,
                            o.percent
                        )
                    } else {
                        o.text.clone()
                    }
                    .into(),
                    text: o.text.as_str().into(),
                    percent: if show { o.percent as i32 } else { 0 },
                    chosen: o.chosen,
                    index: i as i32,
                })
                .collect();
            let mut meta = tr1(l, Key::poll_votes, &view::group_digits(p.total_voters));
            if p.closed {
                meta = format!("{} · {}", meta, tr(l, Key::poll_closed));
            }
            (
                SharedString::from(p.question.as_str()),
                SharedString::from(meta),
                ModelRc::new(VecModel::from(opts)),
            )
        }
        None => (
            SharedString::new(),
            SharedString::new(),
            ModelRc::new(VecModel::from(Vec::<PollOptRow>::new())),
        ),
    };
    let aspect = if m.media.width > 0 && m.media.height > 0 {
        (m.media.height as f32 / m.media.width as f32).clamp(0.4, 1.6)
    } else {
        0.75
    };
    let fname = match m.media.kind {
        MediaKind::Voice => tr(l, Key::voice_message).to_string(),
        _ if m.media.name.is_empty() => String::new(),
        _ => m.media.name.clone(),
    };
    MsgRow {
        kind,
        text: if m.media.kind == MediaKind::Sticker {
            m.media.emoji.as_str().into()
        } else if m.deleted {
            format!("🗑 {}", m.text).into()
        } else {
            m.text.as_str().into()
        },
        link: m
            .link
            .as_ref()
            .map(|p| {
                let d: String = p.description.chars().take(120).collect();
                format!("{}\n{}", p.title, d).trim().to_string()
            })
            .unwrap_or_default()
            .into(),
        poll_q,
        poll_meta,
        poll_opts,
        time: {
            let clock = cloudora_core::timefmt::clock(m.date, off);
            let clock = if m.edited {
                format!("{} {}", tr(l, Key::edited), clock)
            } else {
                clock
            };
            if m.views > 0 {
                format!("👁 {}  {}", view::compact_count(m.views), clock).into()
            } else {
                clock.into()
            }
        },
        id: m.id.to_string().into(),
        reply: st.reply_preview(m).into(),
        forwarded: if m.forwarded {
            tr(l, Key::forwarded).into()
        } else {
            SharedString::new()
        },
        reactions: m
            .reactions
            .iter()
            .map(|r| {
                if r.mine {
                    format!("[{} {}]", r.emoji, r.count)
                } else {
                    format!("{} {}", r.emoji, r.count)
                }
            })
            .collect::<Vec<_>>()
            .join("  ")
            .into(),
        sender: st.user_name(m.sender).into(),
        outgoing: m.outgoing,
        pending: m.pending,
        has_img: img.is_some(),
        img: img.unwrap_or_default(),
        aspect,
        fname: fname.into(),
        fsize: if m.media.size > 0 {
            view::file_size(m.media.size).into()
        } else {
            SharedString::new()
        },
        fid: m.media.file_id.to_string().into(),
    }
}

fn refresh_messages(ui: &MainWindow, s: &Session) {
    let (l, query) = with_state(|st| (st.settings.lang, st.msg_query.clone()));
    ui.set_pinned_text(
        s.with_store(|st| st.pinned_message().map(|p| short(&p.1)))
            .unwrap_or_default()
            .into(),
    );
    let (now, off) = (now_unix(), local_offset(now_unix()));
    let rows: Vec<MsgRow> = s.with_store(|st| {
        let list: &[Message] = if query.trim().is_empty() {
            st.messages()
        } else {
            st.search_results()
        };
        // The two newest playable animations are animated; the others show their first frame.
        let active: Vec<String> = list
            .iter()
            .rev()
            .filter(|m| m.media.animated && m.media.anim.playable(anim::video_supported()))
            .take(2)
            .map(|m| m.id.to_string())
            .collect();
        anim::set_active(&active);
        let mut out = Vec::with_capacity(list.len() + 8);
        let mut prev = 0i64;
        for m in list {
            if prev == 0 || view::different_day(prev, m.date, off) {
                out.push(MsgRow {
                    kind: 9,
                    text: view::day_label(l, m.date, now, off).into(),
                    ..Default::default()
                });
            }
            prev = m.date;
            out.push(message_row(st, m, l, off, &active));
        }
        out
    });
    ui.set_messages(ModelRc::new(VecModel::from(rows)));
    // Keep the view where it is when an older page was added at the top.
    let chat = ui.get_open_id().parse::<i64>().unwrap_or(0);
    let oldest = s.with_store(|st| st.oldest_message_id()).unwrap_or(0);
    let older_page = with_state(|st| {
        let was = st.last_oldest;
        st.last_oldest = (chat, oldest);
        was.0 == chat && was.1 != 0 && oldest != 0 && oldest < was.1
    });
    if !older_page {
        ui.set_scroll_tick(ui.get_scroll_tick().wrapping_add(1));
    }
}

/// Connection banner text and the unread count in the window title.
fn refresh_status(ui: &MainWindow, s: &Session) {
    let l = lang();
    let (conn, unread) = s.with_store(|st| (st.connection(), st.total_unread()));
    let text = match conn {
        Connection::Ready => "",
        Connection::Connecting => tr(l, Key::connecting),
        Connection::Updating => tr(l, Key::updating),
        Connection::WaitingForNetwork => tr(l, Key::waiting_network),
    };
    ui.set_conn_text(text.into());
    ui.set_window_title(if unread > 0 {
        format!("({}) Cloudora", unread).into()
    } else {
        "Cloudora".into()
    });
}

fn audience_label(l: Lang, a: Audience) -> &'static str {
    match a {
        Audience::Everybody => tr(l, Key::everybody),
        Audience::Contacts => tr(l, Key::my_contacts),
        Audience::Nobody => tr(l, Key::nobody),
    }
}

/// Draws the privacy / sessions / blocked sheet from current store data.
fn render_account_sheet(ui: &MainWindow, s: &Session, kind: u8) {
    let l = lang();
    with_state(|st| st.sheet_kind = kind);
    match kind {
        1 => {
            let (priv_, (files, db)) = s.with_store(|st| (st.privacy(), st.storage()));
            let names = [
                Key::last_seen_priv,
                Key::photo_priv,
                Key::calls_priv,
                Key::forwards_priv,
            ];
            let mut items: Vec<_> = names
                .iter()
                .enumerate()
                .map(|(i, k)| {
                    item(
                        &format!("{}: {}", tr(l, *k), audience_label(l, priv_[i])),
                        &format!("priv:{i}"),
                    )
                })
                .collect();
            items.push(item(tr(l, Key::sessions), "sessions"));
            items.push(item(tr(l, Key::blocked_users), "blocked"));
            items.push((
                format!(
                    "{}: {}",
                    tr(l, Key::storage),
                    tr1(l, Key::storage_used, &view::file_size(files))
                        .replace("{1}", &view::file_size(db))
                ),
                "noop".to_string(),
                false,
                true,
            ));
            items.push(danger(tr(l, Key::clear_cache), "clear"));
            show_sheet(ui, tr(l, Key::privacy_security), items);
        }
        2 => {
            let list: Vec<_> = s.with_store(|st| st.sessions().to_vec());
            let off = local_offset(now_unix());
            let mut items: Vec<_> = list
                .iter()
                .map(|x| {
                    let when = if x.current {
                        tr(l, Key::this_device).to_string()
                    } else {
                        view::list_time(l, x.last_active, now_unix(), off)
                    };
                    (
                        format!("{} · {} · {}", x.device, x.app, when),
                        if x.current {
                            "noop".to_string()
                        } else {
                            format!("endses:{}", x.id)
                        },
                        !x.current,
                        x.current,
                    )
                })
                .collect();
            if list.len() > 1 {
                items.push(danger(tr(l, Key::end_other_sessions), "endothers"));
            }
            show_sheet(ui, tr(l, Key::sessions), items);
        }
        3 => {
            let list: Vec<_> = s.with_store(|st| st.blocked().to_vec());
            let items: Vec<_> = if list.is_empty() {
                vec![item(tr(l, Key::no_blocked), "noop")]
            } else {
                list.iter()
                    .map(|(id, name)| {
                        item(
                            &format!("{} — {}", name, tr(l, Key::unblock)),
                            &format!("unblock:{id}"),
                        )
                    })
                    .collect()
            };
            show_sheet(ui, tr(l, Key::blocked_users), items);
        }
        _ => {}
    }
}

fn refresh_profile(ui: &MainWindow, s: &Session) {
    s.with_store(|st| {
        ui.set_profile_name(st.me_name().into());
        let d = st.me_details();
        ui.set_profile_phone(d.phone.as_str().into());
        ui.set_profile_username(d.username.as_str().into());
    });
}

fn show_sheet(ui: &MainWindow, title: &str, items: Vec<(String, String, bool, bool)>) {
    let rows: Vec<SheetItem> = items
        .into_iter()
        .map(|(label, action, danger, accent)| SheetItem {
            label: label.into(),
            action: action.into(),
            danger,
            accent,
        })
        .collect();
    ui.set_sheet_title(title.into());
    ui.set_sheet_items(ModelRc::new(VecModel::from(rows)));
    ui.set_sheet_open(true);
}

fn item(label: &str, action: &str) -> (String, String, bool, bool) {
    (label.to_string(), action.to_string(), false, false)
}

fn danger(label: &str, action: &str) -> (String, String, bool, bool) {
    (label.to_string(), action.to_string(), true, false)
}

fn set_prefill(ui: &MainWindow, text: &str) {
    ui.set_prefill(text.into());
    ui.set_prefill_tick(ui.get_prefill_tick().wrapping_add(1));
}

fn clear_compose_state(ui: &MainWindow) {
    with_state(|st| {
        st.reply_to = 0;
        st.editing = 0;
    });
    ui.set_banner("".into());
}

fn short(text: &str) -> String {
    let t: String = text.chars().take(80).collect();
    t.replace('\n', " ")
}

fn open_chat_ui(ui: &MainWindow, s: &Session, cid: i64) {
    with_state(|st| {
        st.msg_query.clear();
        st.selected.clear();
    });
    clear_compose_state(ui);
    s.open_chat(cid);
    ui.set_open_id(cid.to_string().into());
    ui.set_chat_open(true);
    ui.set_info_open(false);
    ui.set_chat_search_open(false);
    refresh_header(ui, s);
    let draft = with_state(|st| st.drafts.get(&cid).cloned().unwrap_or_default());
    set_prefill(ui, &draft);
}

/// Title, subtitle, avatar and info-panel text of the open chat.
fn refresh_header(ui: &MainWindow, s: &Session) {
    let Ok(id) = ui.get_open_id().parse::<i64>() else {
        return;
    };
    let l = lang();
    let (now, off) = (now_unix(), local_offset(now_unix()));
    s.with_store(|st| {
        let Some(c) = st.chat(id) else { return };
        ui.set_open_title(c.title.as_str().into());
        ui.set_open_subtitle(view::chat_subtitle(st, c, l, now, off).into());
        ui.set_open_initial(initial(&c.title));
        let av = avatar_image(&st.avatar_path(c));
        ui.set_open_has_avatar(av.is_some());
        ui.set_open_avatar(av.unwrap_or_default());
        ui.set_private_chat(matches!(c.kind, ChatKind::Private(_)));
        ui.set_group_chat(!matches!(c.kind, ChatKind::Private(_)));
        let d = st.details(id).cloned().unwrap_or_default();
        ui.set_info_username(d.username.into());
        ui.set_info_phone(d.phone.into());
        ui.set_info_desc(d.description.into());
    });
}

fn qr_image(link: &str, ui: &MainWindow) -> Option<Image> {
    let code = qr::encode_text(link)?;
    // Whole-pixel scale so the code stays crisp; the quiet zone is 2 modules.
    let scale = (232 / (code.size + 4)).max(2);
    let (w, h, px) = code.to_rgba(scale, 2, [0, 0, 0, 255], [255, 255, 255, 255]);
    let mut buf = SharedPixelBuffer::<Rgba8Pixel>::new(w, h);
    buf.make_mut_bytes().copy_from_slice(&px);
    ui.set_qr_px(w as i32);
    Some(Image::from_rgba8(buf))
}

fn fatal(ui: &MainWindow, key: Key) {
    ui.set_notice(tr(lang(), key).into());
    ui.set_screen(5);
}

fn pick_images() -> Vec<String> {
    rfd::FileDialog::new()
        .add_filter("Images", &["jpg", "jpeg", "png", "webp", "gif", "bmp"])
        .pick_files()
        .unwrap_or_default()
        .into_iter()
        .map(|p| p.to_string_lossy().into_owned())
        .collect()
}

fn pick_file(images_only: bool) -> Option<String> {
    let mut d = rfd::FileDialog::new();
    if images_only {
        d = d.add_filter("Images", &["jpg", "jpeg", "png", "webp", "gif", "bmp"]);
    }
    d.pick_file().map(|p| p.to_string_lossy().into_owned())
}

fn lang_code(l: Lang) -> &'static str {
    l.code()
}

/// Opens the text prompt for `action`.
fn open_prompt(ui: &MainWindow, action: &str, title: &str, hint: &str, secret: bool) {
    with_state(|st| st.prompt_action = action.to_string());
    ui.set_prompt_title(title.into());
    ui.set_prompt_hint(hint.into());
    ui.set_prompt_secret(secret);
    ui.set_sheet_open(false);
    ui.set_prompt_open(true);
}

fn save_settings() {
    with_state(|st| st.settings.save(&st.data_dir));
}

fn set_emoji(ui: &MainWindow, cat: usize) {
    with_state(|st| st.emoji_cat = cat);
    let rows: Vec<ModelRc<SharedString>> = emoji::rows(cat, 8)
        .into_iter()
        .map(|r| {
            ModelRc::new(VecModel::from(
                r.into_iter().map(SharedString::from).collect::<Vec<_>>(),
            ))
        })
        .collect();
    ui.set_emoji_rows(ModelRc::new(VecModel::from(rows)));
    let tabs: Vec<SharedString> = emoji::CATEGORIES.iter().map(|c| c.0.into()).collect();
    ui.set_emoji_tabs(ModelRc::new(VecModel::from(tabs)));
}

fn more_sheet(ui: &MainWindow) {
    let l = lang();
    let (auto, has_pin, saver, hide_st, hidden) = with_state(|st| {
        (
            st.settings.autostart,
            !st.settings.lock_hash.is_empty(),
            st.settings.data_saver,
            st.settings.hide_stories,
            st.settings.start_hidden,
        )
    });
    let keep = SESSION_KEEP_DELETED.with(|k| k.get());
    let mark = |on: bool| if on { "✔ " } else { "" };
    let mut items = vec![
        item(tr(l, Key::edit_name), "m:name"),
        item(tr(l, Key::edit_bio), "m:bio"),
        item(tr(l, Key::edit_username), "m:username"),
        item(tr(l, Key::add_contact), "m:contact"),
        item(tr(l, Key::create_group), "m:group"),
        item(tr(l, Key::search_public), "m:public"),
        item(tr(l, Key::proxy), "m:proxy"),
        item(tr(l, Key::proxy_off), "m:proxyoff"),
        item(
            &format!("{}{}", mark(keep), tr(l, Key::keep_deleted)),
            "m:keepdel",
        ),
        item(tr(l, Key::mute_words), "m:mutewords"),
        item(tr(l, Key::quick_replies), "m:quick"),
        item(
            &format!("{}{}", mark(auto), tr(l, Key::autostart)),
            "m:autostart",
        ),
        item(
            &format!("{}{}", mark(saver), tr(l, Key::data_saver)),
            "m:t:saver",
        ),
        item(
            &format!("{}{}", mark(hide_st), tr(l, Key::hide_stories)),
            "m:t:stories",
        ),
        item(
            &format!("{}{}", mark(hidden), tr(l, Key::start_hidden)),
            "m:t:hidden",
        ),
        item(tr(l, Key::poll_create), "m:poll"),
        item(tr(l, Key::set_pin), "m:pinset"),
        item(tr(l, Key::check_updates), "m:update"),
        item(tr(l, Key::accounts), "m:accounts"),
        item(tr(l, Key::modules), "m:mods"),
        item(tr(l, Key::secret_chat), "m:secret"),
        item(tr(l, Key::custom_accent), "m:accent"),
        item(tr(l, Key::set_profile_photo), "m:photo"),
        item(tr(l, Key::mark_all_read), "m:readall"),
        item(tr(l, Key::two_step), "m:2fa"),
        item(tr(l, Key::two_step_remove), "m:2farm"),
    ];
    if has_pin {
        items.push(item(tr(l, Key::remove_pin), "m:pinrm"));
    }
    show_sheet(ui, tr(l, Key::more_settings), items);
}

thread_local! {
    static SESSION_KEEP_DELETED: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

fn check_updates(weak: slint::Weak<MainWindow>, manual: bool) {
    std::thread::spawn(move || {
        let latest =
            notify::http_get(update::LATEST_RELEASE_API).and_then(|b| update::latest_from_json(&b));
        let _ = weak.upgrade_in_event_loop(move |ui| {
            let l = lang();
            match latest {
                Some((tag, _)) if update::is_newer(env!("CARGO_PKG_VERSION"), &tag) => {
                    ui.set_toast(tr1(l, Key::update_available, &tag).into());
                }
                _ if manual => ui.set_toast(tr(l, Key::up_to_date).into()),
                _ => {}
            }
        });
    });
}

fn now_plus(secs: i64) -> i64 {
    now_unix() + secs
}

/// Actions added in the later batches. `Some(keep_open)` when the action was handled.
fn extra_action(
    ui: &MainWindow,
    s: &Session,
    action: &str,
    msg: i64,
    chat: i64,
    open: i64,
) -> Option<bool> {
    let l = lang();
    match action {
        "translate" => {
            s.translate(open, msg, lang_code(l));
            return Some(false);
        }
        "copy" => {
            if let Some(t) = s.with_store(|st| st.message(msg).map(|m| m.text.clone())) {
                notify::copy_text(&t);
            }
            return Some(false);
        }
        "remind" => {
            show_sheet(
                ui,
                tr(l, Key::remind_me),
                vec![
                    item(tr(l, Key::remind_10m), "rem:600"),
                    item(tr(l, Key::remind_1h), "rem:3600"),
                    item(tr(l, Key::remind_tomorrow), "rem:86400"),
                ],
            );
            return Some(true);
        }
        "info" => {
            let lines = s.with_store(|st| {
                st.message(msg).map(|m| {
                    let off = local_offset(m.date);
                    vec![
                        format!("ID: {}", m.id),
                        format!("Chat: {}", m.chat_id),
                        format!("Sender: {}", m.sender),
                        format!(
                            "{} {}",
                            cloudora_core::timefmt::civil_from_days(
                                (m.date + off).div_euclid(86_400)
                            )
                            .0,
                            cloudora_core::timefmt::clock(m.date, off)
                        ),
                    ]
                })
            })?;
            show_sheet(
                ui,
                tr(l, Key::message_info),
                lines.iter().map(|t| item(t, "noop")).collect(),
            );
            return Some(true);
        }
        "noop" => return Some(true),
        "delcontact" => {
            if let Some(ChatKind::Private(uid)) = s.with_store(|st| st.chat(chat).map(|c| c.kind)) {
                s.remove_contact(uid);
                ui.set_toast(tr(l, Key::done).into());
            }
            return Some(false);
        }
        "admin" => {
            s.load_admin_members(chat);
            return Some(false);
        }
        "members" => {
            s.load_members(chat);
            return Some(false);
        }
        "invite" => {
            s.invite_link(chat);
            return Some(false);
        }
        "autodel" => {
            show_sheet(
                ui,
                tr(l, Key::auto_delete),
                vec![
                    item(tr(l, Key::auto_off), "ad:0"),
                    item(tr(l, Key::auto_day), "ad:86400"),
                    item(tr(l, Key::auto_week), "ad:604800"),
                    item(tr(l, Key::auto_month), "ad:2678400"),
                ],
            );
            return Some(true);
        }
        "leave" => {
            show_sheet(
                ui,
                tr(l, Key::leave_confirm),
                vec![
                    danger(tr(l, Key::leave_chat), "leave_yes"),
                    item(tr(l, Key::cancel), "noop_close"),
                ],
            );
            return Some(true);
        }
        "leave_yes" => {
            s.leave_chat(chat);
            return Some(false);
        }
        "noop_close" => return Some(false),
        "export_html" | "export_json" => {
            let html = action == "export_html";
            let name = s
                .with_store(|st| st.chat(chat).map(|c| c.title.clone()))
                .unwrap_or_else(|| "chat".into());
            let ext = if html { "html" } else { "jsonl" };
            let safe: String = name
                .chars()
                .map(|c| if c.is_alphanumeric() { c } else { '_' })
                .collect();
            if let Some(p) = rfd::FileDialog::new()
                .set_file_name(format!("{safe}.{ext}"))
                .save_file()
            {
                s.export_chat(
                    chat,
                    p.to_string_lossy().into_owned(),
                    local_offset(now_unix()),
                );
            }
            return Some(false);
        }
        "m:name" => open_prompt(ui, "name", tr(l, Key::edit_name), "First Last", false),
        "m:bio" => open_prompt(ui, "bio", tr(l, Key::edit_bio), "", false),
        "m:username" => open_prompt(ui, "username", tr(l, Key::edit_username), "@name", false),
        "m:contact" => open_prompt(
            ui,
            "contact",
            tr(l, Key::add_contact),
            "+8801…, First Last",
            false,
        ),
        "m:group" => open_prompt(ui, "group", tr(l, Key::create_group), "", false),
        "m:public" => open_prompt(ui, "public", tr(l, Key::search_public), "", false),
        "m:proxy" => open_prompt(
            ui,
            "proxy",
            tr(l, Key::proxy),
            tr(l, Key::proxy_hint),
            false,
        ),
        "m:proxyoff" => {
            s.disable_proxy();
            ui.set_toast(tr(l, Key::done).into());
            return Some(false);
        }
        "m:keepdel" => {
            let on = !SESSION_KEEP_DELETED.with(|k| k.get());
            SESSION_KEEP_DELETED.with(|k| k.set(on));
            s.set_keep_deleted(on);
            more_sheet(ui);
            return Some(true);
        }
        "m:mutewords" => open_prompt(
            ui,
            "mutewords",
            tr(l, Key::mute_words),
            "spam, promo",
            false,
        ),
        "m:quick" => {
            let list = with_state(|st| st.settings.quick_replies.clone());
            let mut items: Vec<_> = list
                .iter()
                .enumerate()
                .map(|(i, t)| item(&short(t), &format!("qr:{i}")))
                .collect();
            items.push((
                tr(l, Key::add_quick_reply).to_string(),
                "qradd".to_string(),
                false,
                true,
            ));
            if !list.is_empty() {
                items.push(danger(tr(l, Key::clear_quick_replies), "qrclear"));
            }
            show_sheet(ui, tr(l, Key::quick_replies), items);
            return Some(true);
        }
        "qradd" => open_prompt(ui, "quick", tr(l, Key::add_quick_reply), "", false),
        "qrclear" => {
            with_state(|st| st.settings.quick_replies.clear());
            save_settings();
            return Some(false);
        }
        "m:t:saver" | "m:t:stories" | "m:t:hidden" => {
            let on = with_state(|st| match action {
                "m:t:saver" => {
                    st.settings.data_saver = !st.settings.data_saver;
                    st.settings.data_saver
                }
                "m:t:stories" => {
                    st.settings.hide_stories = !st.settings.hide_stories;
                    st.settings.hide_stories
                }
                _ => {
                    st.settings.start_hidden = !st.settings.start_hidden;
                    st.settings.start_hidden
                }
            });
            save_settings();
            if action == "m:t:saver" {
                s.set_data_saver(on);
            }
            refresh_chats(ui, s);
            more_sheet(ui);
            return Some(true);
        }
        "m:poll" => {
            if ui.get_open_id().parse::<i64>().is_ok() {
                open_prompt(
                    ui,
                    "poll",
                    tr(l, Key::poll_create),
                    tr(l, Key::poll_hint),
                    false,
                );
            }
            return Some(false);
        }
        "m:autostart" => {
            let on = with_state(|st| {
                st.settings.autostart = !st.settings.autostart;
                st.settings.autostart
            });
            save_settings();
            if let Ok(exe) = std::env::current_exe() {
                notify::set_autostart(on, &exe);
            }
            more_sheet(ui);
            return Some(true);
        }
        "m:accounts" => {
            let (base, cur) = with_state(|st| (st.data_dir.clone(), st.account));
            let mut items: Vec<_> = accounts::load(&base)
                .into_iter()
                .map(|a| {
                    let mark = if a.id == cur { "✓ " } else { "" };
                    item(&format!("{mark}{}", a.label), &format!("acc:{}", a.id))
                })
                .collect();
            items.push(item(tr(l, Key::add_account), "accadd"));
            items.push(danger(tr(l, Key::remove_account), "accrm"));
            show_sheet(
                ui,
                &format!(
                    "{} · {}",
                    tr(l, Key::accounts),
                    tr(l, Key::account_switch_note)
                ),
                items,
            );
            return Some(false);
        }
        "m:mods" => {
            show_modules(ui);
            return Some(false);
        }
        "m:secret" => {
            s.load_contacts();
            with_state(|st| st.sheet_kind = 5);
            return Some(false);
        }
        "m:photo" => {
            if let Some(p) = pick_file(true) {
                s.set_profile_photo(&p);
                ui.set_toast(tr(l, Key::done).into());
            }
            return Some(false);
        }
        "m:accent" => open_prompt(ui, "accent", tr(l, Key::custom_accent), "#3390ec", false),
        "m:readall" => {
            s.mark_all_read();
            ui.set_toast(tr(l, Key::done).into());
            return Some(false);
        }
        "m:2fa" => open_prompt(ui, "pwold_set", tr(l, Key::two_step_old), "", true),
        "m:2farm" => open_prompt(ui, "pwold_rm", tr(l, Key::two_step_old), "", true),
        "m:pinset" => open_prompt(ui, "pinset", tr(l, Key::set_pin), "", true),
        "m:pinrm" => {
            with_state(|st| {
                st.settings.lock_salt.clear();
                st.settings.lock_hash.clear();
            });
            save_settings();
            ui.set_toast(tr(l, Key::done).into());
            return Some(false);
        }
        "m:update" => {
            check_updates(ui.as_weak(), true);
            return Some(false);
        }
        _ => {}
    }
    if let Some(secs) = action
        .strip_prefix("rem:")
        .and_then(|v| v.parse::<i64>().ok())
    {
        if let Some(t) = s.with_store(|st| st.message(msg).map(|m| st.reply_preview_text(m))) {
            s.remind_me(&t, now_plus(secs));
            ui.set_toast(tr(l, Key::reminder_set).into());
        }
        return Some(false);
    }
    if let Some(secs) = action
        .strip_prefix("ad:")
        .and_then(|v| v.parse::<i64>().ok())
    {
        s.set_auto_delete(chat, secs);
        return Some(false);
    }
    if let Some(i) = action
        .strip_prefix("link:")
        .and_then(|v| v.parse::<usize>().ok())
    {
        let links = s
            .with_store(|st| st.message(msg).map(|m| ctext::links(&m.text, &m.entities)))
            .unwrap_or_default();
        if let Some(u) = links.get(i) {
            notify::open_url(u);
        }
        return Some(false);
    }
    if let Some(u) = action.strip_prefix("openurl:") {
        notify::open_url(u);
        return Some(false);
    }
    if let Some(id) = action.strip_prefix("mod:") {
        install_module(ui, id);
        return Some(false);
    }
    if let Some(id) = action
        .strip_prefix("acc:")
        .and_then(|v| v.parse::<u32>().ok())
    {
        switch_account(id);
        return Some(false);
    }
    if action == "accadd" {
        let base = with_state(|st| st.data_dir.clone());
        switch_account(accounts::add(&base));
        return Some(false);
    }
    if action == "accrm" {
        let (base, cur) = with_state(|st| (st.data_dir.clone(), st.account));
        let items: Vec<_> = accounts::load(&base)
            .into_iter()
            .filter(|a| a.id != 0 && a.id != cur)
            .map(|a| danger(&a.label, &format!("accdel:{}", a.id)))
            .collect();
        show_sheet(ui, tr(l, Key::remove_account), items);
        return Some(false);
    }
    if let Some(id) = action
        .strip_prefix("accdel:")
        .and_then(|v| v.parse::<u32>().ok())
    {
        let base = with_state(|st| st.data_dir.clone());
        accounts::remove(&base, id);
        ui.set_toast(tr(l, Key::done).into());
        return Some(false);
    }
    if let Some(rest) = action.strip_prefix("ban:") {
        if let Some((c, u)) = rest.split_once(':') {
            if let (Ok(c), Ok(u)) = (c.parse::<i64>(), u.parse::<i64>()) {
                s.set_member_banned(c, u, true);
                ui.set_toast(tr(l, Key::done).into());
            }
        }
        return Some(false);
    }
    if let Some(id) = action
        .strip_prefix("open:")
        .and_then(|v| v.parse::<i64>().ok())
    {
        open_chat_ui(ui, s, id);
        return Some(false);
    }
    if let Some(i) = action
        .strip_prefix("qr:")
        .and_then(|v| v.parse::<usize>().ok())
    {
        let t = with_state(|st| st.settings.quick_replies.get(i).cloned());
        if let Some(t) = t {
            let cur = ui.get_open_id().parse::<i64>().unwrap_or(0);
            let draft = with_state(|st| st.drafts.get(&cur).cloned().unwrap_or_default());
            set_prefill(ui, &format!("{draft}{t}"));
        }
        return Some(false);
    }
    if let Some(uid) = action
        .strip_prefix("sec:")
        .and_then(|v| v.parse::<i64>().ok())
    {
        s.start_secret_chat(uid);
        return Some(false);
    }
    if let Some(uid) = action
        .strip_prefix("grp:")
        .and_then(|v| v.parse::<i64>().ok())
    {
        let title = with_state(|st| std::mem::take(&mut st.pending_group_title));
        s.create_group(&title, &[uid]);
        return Some(false);
    }
    None
}

fn prompt_accepted(ui: &MainWindow, s: &Session, text: &str) {
    let l = lang();
    let action = with_state(|st| std::mem::take(&mut st.prompt_action));
    let text = text.trim();
    if text.is_empty() {
        return;
    }
    match action.as_str() {
        "name" => {
            let (f, la) = text.split_once(' ').unwrap_or((text, ""));
            s.set_my_name(f, la);
        }
        "bio" => s.set_my_bio(text),
        "username" => s.set_my_username(text),
        "contact" => {
            let (phone, name) = text.split_once(',').unwrap_or((text, ""));
            let (f, la) = name.trim().split_once(' ').unwrap_or((name.trim(), ""));
            s.add_contact(phone, f, la);
        }
        "group" => {
            with_state(|st| st.pending_group_title = text.to_string());
            s.load_contacts();
            // The contacts sheet that follows offers "grp:<id>" for this purpose.
            with_state(|st| st.sheet_kind = 4);
        }
        "public" => s.search_public(text),
        "proxy" => {
            if !s.set_proxy(text) {
                ui.set_toast(tr(l, Key::proxy_bad).into());
            }
        }
        "mutewords" => {
            with_state(|st| st.settings.mute_words = text.to_string());
            save_settings();
        }
        "quick" => {
            with_state(|st| st.settings.quick_replies.push(text.to_string()));
            save_settings();
        }
        "pinset" => {
            if applock::valid_pin(text) {
                let salt = random_hex(16);
                let hash = applock::make_hash(&salt, text);
                with_state(|st| {
                    st.settings.lock_salt = salt;
                    st.settings.lock_hash = hash;
                });
                save_settings();
                ui.set_toast(tr(l, Key::saved_ok).into());
            } else {
                ui.set_toast(tr(l, Key::bad_pin).into());
            }
        }
        "accent" => {
            let v = if text.trim() == "-" {
                Some(0)
            } else {
                theme::parse_hex(text)
            };
            if let Some(v) = v {
                with_state(|st| st.settings.accent = v);
                save_settings();
                let t = with_state(|st| current_theme(&st.settings));
                apply_theme(ui, &t);
            } else {
                ui.set_toast(tr(l, Key::not_found).into());
            }
        }
        "poll" => {
            let ok = ui
                .get_open_id()
                .parse::<i64>()
                .is_ok_and(|id| s.send_poll(id, text));
            if !ok {
                ui.set_toast(tr(l, Key::poll_bad).into());
            }
        }
        "pwold_set" => {
            let old = if text == "-" { "" } else { text };
            with_state(|st| st.prompt_action = format!("pwnew:{old}"));
            open_prompt(
                ui,
                &format!("pwnew:{old}"),
                tr(l, Key::two_step_set),
                "",
                true,
            );
        }
        "pwold_rm" => {
            let old = if text == "-" { "" } else { text };
            s.set_password(old, "", "");
            ui.set_toast(tr(l, Key::two_step_done).into());
        }
        a if a.starts_with("pwnew:") => {
            s.set_password(&a["pwnew:".len()..], text, "");
            ui.set_toast(tr(l, Key::two_step_done).into());
        }
        _ => {}
    }
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = MainWindow::new()?;

    let data_dir = default_data_dir();
    let account = accounts::from_args(&std::env::args().collect::<Vec<_>>());
    let settings = Settings::load(&data_dir);
    with_state_init(State {
        settings: settings.clone(),
        data_dir: data_dir.clone(),
        chat_query: String::new(),
        msg_query: String::new(),
        avatars: HashMap::new(),
        photos: Vec::new(),
        archived: false,
        target_msg: 0,
        target_chat: 0,
        reply_to: 0,
        editing: 0,
        drafts: HashMap::new(),
        last_oldest: (0, 0),
        sheet_kind: 0,
        folder: 0,
        prompt_action: String::new(),
        emoji_cat: 0,
        pending_group_title: String::new(),
        selected: Vec::new(),
        account,
        recording: None,
    });
    apply_theme(&ui, &current_theme(&settings));
    apply_strings(&ui, settings.lang);
    ui.set_notifications_on(settings.notifications);
    ui.set_enter_to_send(settings.enter_to_send);
    ui.set_read_receipts_on(settings.read_receipts);
    ui.set_locked(!settings.lock_hash.is_empty());
    if settings.check_updates {
        check_updates(ui.as_weak(), false);
    }
    // Crash log next to the settings: a panic message survives for bug reports.
    {
        let log = data_dir.join("crash.log");
        std::panic::set_hook(Box::new(move |info| {
            let _ = std::fs::write(&log, format!("{info}\n"));
        }));
    }
    ui.set_font_percent(settings.font_percent as i32);
    ui.set_compact_on(settings.compact);
    {
        let g = ui.global::<Theme>();
        g.set_font_scale(settings.font_percent as f32 / 100.0);
        g.set_compact(settings.compact);
    }

    let Some((api_id, api_hash)) = credentials() else {
        fatal(&ui, Key::err_no_creds);
        return ui.run();
    };
    let td = match TdJson::open(&td_library_path()) {
        Ok(t) => t,
        Err(_) => {
            fatal(&ui, Key::err_no_tdlib);
            return ui.run();
        }
    };

    let cfg = Config {
        api_id,
        api_hash,
        data_dir: accounts::dir_for(&data_dir, account),
        language: settings.lang.code().into(),
        app_version: env!("CARGO_PKG_VERSION").into(),
    };
    let (session, events) = Session::start(cfg, Arc::new(td));
    let session = Arc::new(session);
    session.set_video_decoder(anim::video_supported());
    session.set_data_saver(settings.data_saver);

    ui.on_submit_phone({
        let s = session.clone();
        move |t| s.submit_phone(&t)
    });
    ui.on_submit_code({
        let s = session.clone();
        move |t| s.submit_code(&t)
    });
    ui.on_submit_password({
        let s = session.clone();
        move |t| s.submit_password(&t)
    });
    ui.on_request_qr({
        let s = session.clone();
        move || s.request_qr()
    });
    ui.on_request_phone({
        let weak = ui.as_weak();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_notice("".into());
                ui.set_screen(1);
            }
        }
    });
    ui.on_log_out({
        let s = session.clone();
        move || s.log_out()
    });
    ui.on_open_chat({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |id| {
            let Ok(cid) = id.parse::<i64>() else { return };
            if let Some(ui) = weak.upgrade() {
                open_chat_ui(&ui, &s, cid);
            }
        }
    });
    ui.on_close_chat({
        let (s, weak) = (session.clone(), ui.as_weak());
        move || {
            s.close_chat();
            if let Some(ui) = weak.upgrade() {
                ui.set_chat_open(false);
                ui.set_open_id("".into());
                clear_compose_state(&ui);
            }
        }
    });
    ui.on_send({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |text| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = ui.get_open_id().parse::<i64>() else {
                return;
            };
            let text = text.trim();
            if text.is_empty() {
                return;
            }
            let (reply_to, editing) = with_state(|st| (st.reply_to, st.editing));
            if editing != 0 {
                s.edit_text(id, editing, text);
            } else if ui.get_silent() {
                s.send_silent(id, text, reply_to);
            } else {
                s.send_reply(id, text, reply_to);
            }
            clear_compose_state(&ui);
            with_state(|st| st.drafts.remove(&id));
            set_prefill(&ui, "");
        }
    });
    ui.on_draft_changed({
        let weak = ui.as_weak();
        move |text| {
            let Some(ui) = weak.upgrade() else { return };
            if let Ok(id) = ui.get_open_id().parse::<i64>() {
                with_state(|st| {
                    if text.is_empty() || st.editing != 0 {
                        if st.editing == 0 {
                            st.drafts.remove(&id);
                        }
                    } else {
                        st.drafts.insert(id, text.to_string());
                    }
                });
            }
        }
    });
    ui.on_cancel_compose({
        let weak = ui.as_weak();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let was_editing = with_state(|st| st.editing != 0);
            clear_compose_state(&ui);
            if was_editing {
                let id = ui.get_open_id().parse::<i64>().unwrap_or(0);
                let draft = with_state(|st| st.drafts.get(&id).cloned().unwrap_or_default());
                set_prefill(&ui, &draft);
            }
        }
    });
    ui.on_load_older({
        let s = session.clone();
        move || s.load_older()
    });
    ui.on_message_menu({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |id| {
            let (Some(ui), Ok(mid)) = (weak.upgrade(), id.parse::<i64>()) else {
                return;
            };
            let l = lang();
            let (can_edit, text_only) = s.with_store(|st| {
                st.message(mid)
                    .map(|m| {
                        (
                            m.can_edit && !m.pending && m.media.kind == MediaKind::None,
                            !m.pending,
                        )
                    })
                    .unwrap_or((false, false))
            });
            if !text_only {
                return;
            }
            with_state(|st| st.target_msg = mid);
            let mut items = vec![
                item("❤", "react:❤"),
                item("👍", "react:👍"),
                item("😂", "react:😂"),
                item(tr(l, Key::reply), "reply"),
            ];
            let picked = with_state(|st| st.selected.clone());
            items.push(item(
                &if picked.contains(&mid) {
                    format!("✓ {}", tr(l, Key::select_msgs))
                } else {
                    tr(l, Key::select_msgs).to_string()
                },
                "sel",
            ));
            if !picked.is_empty() {
                let n = picked.len().to_string();
                items.push(item(&tr1(l, Key::forward_selected, &n), "selfwd"));
                items.push(danger(&tr1(l, Key::delete_selected, &n), "seldel"));
                items.push(item(tr(l, Key::clear_selection), "selclr"));
            }
            let (has_text, links) = s.with_store(|st| {
                st.message(mid)
                    .map(|m| (!m.text.is_empty(), ctext::links(&m.text, &m.entities)))
                    .unwrap_or_default()
            });
            if has_text {
                items.push(item(tr(l, Key::translate), "translate"));
                items.push(item(tr(l, Key::copy), "copy"));
            }
            items.push(item(tr(l, Key::copy_link), "mlink"));
            items.push(item(tr(l, Key::remind_me), "remind"));
            for (i, url) in links.iter().take(4).enumerate() {
                let label: String = url.chars().take(48).collect();
                items.push(item(
                    &format!("{}: {}", tr(l, Key::open_link), label),
                    &format!("link:{i}"),
                ));
            }
            if can_edit {
                items.push(item(tr(l, Key::edit), "edit"));
            }
            items.push(item(tr(l, Key::forward), "forward"));
            items.push(item(tr(l, Key::forward_no_author), "forwardcopy"));
            items.push(item(tr(l, Key::message_info), "info"));
            items.push(danger(tr(l, Key::delete), "delete"));
            show_sheet(&ui, "", items);
        }
    });
    ui.on_chat_menu({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |id| {
            let (Some(ui), Ok(cid)) = (weak.upgrade(), id.parse::<i64>()) else {
                return;
            };
            let l = lang();
            let Some((title, pinned, muted, archived, group)) = s.with_store(|st| {
                st.chat(cid).map(|c| {
                    (
                        c.title.clone(),
                        c.pinned,
                        c.muted,
                        c.archive_order > 0,
                        matches!(c.kind, ChatKind::Basic(_) | ChatKind::Super { .. }),
                    )
                })
            }) else {
                return;
            };
            with_state(|st| st.target_chat = cid);
            let items = vec![
                if pinned {
                    item(tr(l, Key::unpin), "unpin")
                } else {
                    item(tr(l, Key::pin), "pin")
                },
                if muted {
                    item(tr(l, Key::unmute), "unmute")
                } else {
                    item(tr(l, Key::mute), "mute")
                },
                if archived {
                    item(tr(l, Key::unarchive), "unarchive")
                } else {
                    item(tr(l, Key::archive), "archive")
                },
                item(tr(l, Key::mark_unread), "unread"),
                item(tr(l, Key::mark_read_now), "read"),
            ];
            let mut items = items;
            if group {
                items.push(item(tr(l, Key::members_list), "members"));
                items.push(item(tr(l, Key::invite_link), "invite"));
                items.push(danger(tr(l, Key::remove_member), "admin"));
            }
            items.push(item(tr(l, Key::auto_delete), "autodel"));
            items.push(item(tr(l, Key::export_html), "export_html"));
            items.push(item(tr(l, Key::export_json), "export_json"));
            if group {
                items.push(danger(tr(l, Key::leave_chat), "leave"));
            } else {
                items.push(danger(tr(l, Key::delete_contact), "delcontact"));
            }
            show_sheet(&ui, &title, items);
        }
    });
    ui.on_sheet_pick({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |action| {
            let Some(ui) = weak.upgrade() else { return };
            let l = lang();
            let action = action.to_string();
            let (msg, chat_target) = with_state(|st| (st.target_msg, st.target_chat));
            let open = ui.get_open_id().parse::<i64>().unwrap_or(0);
            let mut keep_open = false;
            if let Some(keep) = extra_action(&ui, &s, &action, msg, chat_target, open) {
                if !keep {
                    ui.set_sheet_open(false);
                    with_state(|st| st.sheet_kind = 0);
                }
                return;
            }
            match action.as_str() {
                "reply" => {
                    let preview = s.with_store(|st| {
                        st.message(msg)
                            .map(|m| st.reply_preview_text(m))
                            .unwrap_or_default()
                    });
                    with_state(|st| {
                        st.reply_to = msg;
                        st.editing = 0;
                    });
                    ui.set_banner(format!("{}: {}", tr(l, Key::reply), short(&preview)).into());
                }
                "edit" => {
                    let text = s.with_store(|st| st.message(msg).map(|m| m.text.clone()));
                    if let Some(text) = text {
                        with_state(|st| {
                            st.editing = msg;
                            st.reply_to = 0;
                        });
                        ui.set_banner(tr(l, Key::editing).into());
                        set_prefill(&ui, &text);
                    }
                }
                "forward" | "forwardcopy" => {
                    let prefix = if action == "forward" { "fwd" } else { "fwdc" };
                    let items: Vec<_> = s.with_store(|st| {
                        st.chat_list()
                            .into_iter()
                            .take(40)
                            .map(|c| item(&c.title, &format!("{prefix}:{}", c.id)))
                            .collect()
                    });
                    show_sheet(&ui, tr(l, Key::forward_to), items);
                    keep_open = true;
                }
                "delete" => {
                    let all = s.with_store(|st| st.message(msg).is_some_and(|m| m.can_delete_all));
                    let mut items = vec![danger(tr(l, Key::delete), "del:me")];
                    if all {
                        items.push(danger(tr(l, Key::delete_for_all), "del:all"));
                    }
                    items.push(item(tr(l, Key::cancel), "cancel"));
                    show_sheet(&ui, tr(l, Key::delete_confirm), items);
                    keep_open = true;
                }
                "mlink" => s.message_link(open, msg),
                "sel" => with_state(|st| {
                    if let Some(p) = st.selected.iter().position(|x| *x == msg) {
                        st.selected.remove(p);
                    } else {
                        st.selected.push(msg);
                    }
                }),
                "selclr" => with_state(|st| st.selected.clear()),
                "seldel" => {
                    let ids = with_state(|st| std::mem::take(&mut st.selected));
                    s.delete_messages(open, &ids, false);
                }
                "selfwd" => {
                    let items: Vec<_> = s.with_store(|st| {
                        st.chat_list()
                            .into_iter()
                            .take(40)
                            .map(|c| item(&c.title, &format!("fwds:{}", c.id)))
                            .collect()
                    });
                    show_sheet(&ui, tr(l, Key::forward_to), items);
                    keep_open = true;
                }
                "del:me" => s.delete_messages(open, &[msg], false),
                "del:all" => s.delete_messages(open, &[msg], true),
                "pin" => s.set_pinned(chat_target, true),
                "unpin" => s.set_pinned(chat_target, false),
                "mute" => s.set_muted(chat_target, true),
                "unmute" => s.set_muted(chat_target, false),
                "archive" => s.set_archived(chat_target, true),
                "unarchive" => s.set_archived(chat_target, false),
                "unread" => s.mark_unread(chat_target),
                "read" => s.mark_read(chat_target),
                "noop" => keep_open = true,
                "sessions" => {
                    s.load_sessions();
                    render_account_sheet(&ui, &s, 2);
                    keep_open = true;
                }
                "blocked" => {
                    s.load_blocked();
                    render_account_sheet(&ui, &s, 3);
                    keep_open = true;
                }
                "endothers" => {
                    s.end_other_sessions();
                    keep_open = true;
                }
                "clear" => {
                    s.clear_cache();
                    keep_open = true;
                }
                a => {
                    if let Some(e) = a.strip_prefix("react:") {
                        let mine = s.with_store(|st| {
                            st.message(msg)
                                .is_some_and(|m| m.reactions.iter().any(|r| r.emoji == e && r.mine))
                        });
                        s.react(open, msg, e, !mine);
                    } else if let Some(to) = a.strip_prefix("fwds:").and_then(|v| v.parse().ok()) {
                        let ids = with_state(|st| std::mem::take(&mut st.selected));
                        s.forward(to, open, &ids);
                    } else if let Some(to) = a.strip_prefix("fwdc:").and_then(|v| v.parse().ok()) {
                        s.forward_copy(to, open, &[msg]);
                    } else if let Some(to) = a.strip_prefix("fwd:").and_then(|v| v.parse().ok()) {
                        s.forward(to, open, &[msg]);
                    } else if let Some(i) = a
                        .strip_prefix("priv:")
                        .and_then(|v| v.parse::<usize>().ok())
                    {
                        let next = s.with_store(|st| match st.privacy().get(i) {
                            Some(Audience::Everybody) => Audience::Contacts,
                            Some(Audience::Contacts) => Audience::Nobody,
                            _ => Audience::Everybody,
                        });
                        s.set_privacy(i, next);
                        render_account_sheet(&ui, &s, 1);
                        keep_open = true;
                    } else if let Some(id) = a.strip_prefix("endses:").and_then(|v| v.parse().ok())
                    {
                        s.end_session(id);
                        keep_open = true;
                    } else if let Some(id) = a.strip_prefix("unblock:").and_then(|v| v.parse().ok())
                    {
                        s.set_blocked(id, false);
                        keep_open = true;
                    } else if let Some(uid) = a.strip_prefix("new:").and_then(|v| v.parse().ok()) {
                        s.start_chat(uid);
                    }
                }
            }
            if !keep_open {
                ui.set_sheet_open(false);
                with_state(|st| st.sheet_kind = 0);
            }
        }
    });
    ui.on_select_folder({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let fid = id.parse::<i64>().unwrap_or(0);
            with_state(|st| st.folder = fid);
            if fid != 0 {
                s.load_folder(fid);
            }
            refresh_chats(&ui, &s);
        }
    });
    ui.on_saved_messages({
        let s = session.clone();
        move || s.open_saved()
    });
    ui.on_set_font_percent({
        let weak = ui.as_weak();
        move |p| {
            let p = p.clamp(80, 140);
            with_state(|st| {
                st.settings.font_percent = p as u32;
                st.settings.save(&st.data_dir);
            });
            if let Some(ui) = weak.upgrade() {
                ui.set_font_percent(p);
                ui.global::<Theme>().set_font_scale(p as f32 / 100.0);
            }
        }
    });
    ui.on_set_compact({
        let weak = ui.as_weak();
        move |on| {
            with_state(|st| {
                st.settings.compact = on;
                st.settings.save(&st.data_dir);
            });
            if let Some(ui) = weak.upgrade() {
                ui.set_compact_on(on);
                ui.global::<Theme>().set_compact(on);
            }
        }
    });
    ui.on_open_more({
        let weak = ui.as_weak();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_settings_open(false);
                more_sheet(&ui);
            }
        }
    });
    ui.on_open_emoji({
        let weak = ui.as_weak();
        move || {
            if let Some(ui) = weak.upgrade() {
                let cat = with_state(|st| st.emoji_cat);
                set_emoji(&ui, cat);
                ui.set_emoji_open(true);
            }
        }
    });
    ui.on_emoji_tab({
        let weak = ui.as_weak();
        move |i| {
            if let Some(ui) = weak.upgrade() {
                set_emoji(&ui, i.max(0) as usize);
            }
        }
    });
    ui.on_emoji_picked({
        let weak = ui.as_weak();
        move |e| {
            let Some(ui) = weak.upgrade() else { return };
            let cur = ui.get_open_id().parse::<i64>().unwrap_or(0);
            let draft = with_state(|st| st.drafts.get(&cur).cloned().unwrap_or_default());
            set_prefill(&ui, &format!("{draft}{e}"));
        }
    });
    ui.on_open_quick({
        let weak = ui.as_weak();
        let s = session.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                let _ = extra_action(&ui, &s, "m:quick", 0, 0, 0);
            }
        }
    });
    ui.on_prompt_accept({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |t| {
            if let Some(ui) = weak.upgrade() {
                prompt_accepted(&ui, &s, &t);
            }
        }
    });
    ui.on_unlock({
        let weak = ui.as_weak();
        move |pin| {
            let Some(ui) = weak.upgrade() else { return };
            let ok = with_state(|st| {
                applock::verify(&st.settings.lock_salt, &st.settings.lock_hash, pin.trim())
            });
            if ok {
                ui.set_lock_error("".into());
                ui.set_locked(false);
            } else {
                ui.set_lock_error(tr(lang(), Key::wrong_pin).into());
            }
        }
    });
    ui.on_open_privacy({
        let (s, weak) = (session.clone(), ui.as_weak());
        move || {
            let Some(ui) = weak.upgrade() else { return };
            s.load_privacy();
            s.load_storage();
            ui.set_settings_open(false);
            render_account_sheet(&ui, &s, 1);
        }
    });
    ui.on_set_read_receipts({
        let weak = ui.as_weak();
        move |on| {
            with_state(|st| {
                st.settings.read_receipts = on;
                st.settings.save(&st.data_dir);
            });
            if let Some(ui) = weak.upgrade() {
                ui.set_read_receipts_on(on);
            }
        }
    });
    ui.on_vote({
        let s = session.clone();
        move |id, index| {
            let Ok(mid) = id.parse::<i64>() else { return };
            let chat = s.with_store(|st| st.open_chat()).unwrap_or(0);
            let next: Option<Vec<i64>> = s.with_store(|st| {
                let p = st.message(mid)?.poll.as_ref()?;
                if p.closed {
                    return None;
                }
                let idx = index as i64;
                let mut chosen: Vec<i64> = p
                    .options
                    .iter()
                    .enumerate()
                    .filter(|(_, o)| o.chosen)
                    .map(|(i, _)| i as i64)
                    .collect();
                if p.multiple {
                    if let Some(pos) = chosen.iter().position(|&c| c == idx) {
                        chosen.remove(pos);
                    } else {
                        chosen.push(idx);
                    }
                    Some(chosen)
                } else if chosen == [idx] {
                    Some(Vec::new()) // tapping your vote again retracts it
                } else {
                    Some(vec![idx])
                }
            });
            if let Some(ids) = next {
                s.vote_poll(chat, mid, &ids);
            }
        }
    });
    ui.on_viewer_closed({
        let weak = ui.as_weak();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_viewer_image(Image::default()); // give the big bitmap back
            }
        }
    });
    ui.on_view_photo({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |fid| {
            let (Some(ui), Ok(fid)) = (weak.upgrade(), fid.parse::<i64>()) else {
                return;
            };
            let path = s.with_store(|st| {
                st.messages()
                    .iter()
                    .find(|m| m.media.file_id == fid)
                    .map(|m| st.media_path(&m.media))
            });
            match path
                .filter(|p| !p.is_empty())
                .and_then(|p| load_image(&p, 1600))
            {
                Some(img) => {
                    ui.set_viewer_image(img);
                    ui.set_viewer_scale(1.0);
                    ui.set_viewer_x(0.0);
                    ui.set_viewer_y(0.0);
                    ui.set_viewer_open(true);
                }
                None => s.open_media(fid),
            }
        }
    });
    ui.on_open_story({
        let s = session.clone();
        move |id| {
            if let Ok(id) = id.parse::<i64>() {
                s.open_story(id);
            }
        }
    });
    ui.on_toggle_record({
        let (s, weak) = (session.clone(), ui.as_weak());
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let l = lang();
            let base = with_state(|st| st.data_dir.clone());
            if let Some(rec) = with_state(|st| st.recording.take()) {
                // Second tap: stop, encode with the add-on, send.
                ui.set_recording(false);
                ui.set_banner("".into());
                let (Ok(chat), Some(enc)) = (
                    ui.get_open_id().parse::<i64>(),
                    modules::find_file(&base, "voice", "opusenc.exe"),
                ) else {
                    return;
                };
                let wav = std::env::temp_dir().join(format!("cloudora-{}.wav", random_hex(6)));
                let s = s.clone();
                std::thread::spawn(move || {
                    if let Some(secs) = rec.finish(&wav) {
                        if let Some(ogg) = voice::encode(&enc, &wav) {
                            s.send_voice(chat, &ogg.to_string_lossy(), secs);
                        }
                    }
                });
                return;
            }
            if modules::find_file(&base, "voice", "opusenc.exe").is_none() {
                show_sheet(
                    &ui,
                    tr(l, Key::voice_needs_module),
                    vec![item(&tr1(l, Key::module_download, "voice"), "mod:voice")],
                );
                return;
            }
            match voice::start() {
                Some(r) => {
                    with_state(|st| st.recording = Some(r));
                    ui.set_recording(true);
                    ui.set_banner(tr(l, Key::recording).into());
                }
                None => ui.set_toast(tr(l, Key::err_generic).into()),
            }
        }
    });
    ui.on_new_chat({
        let s = session.clone();
        move || s.load_contacts()
    });
    ui.on_toggle_archive({
        let (s, weak) = (session.clone(), ui.as_weak());
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let now_archived = with_state(|st| {
                st.archived = !st.archived;
                st.archived
            });
            ui.set_archive_view(now_archived);
            if now_archived {
                s.load_archive();
            }
            refresh_chats(&ui, &s);
        }
    });
    ui.on_attach_photo({
        let (s, weak) = (session.clone(), ui.as_weak());
        move || {
            let Some(ui) = weak.upgrade() else { return };
            if let Ok(id) = ui.get_open_id().parse::<i64>() {
                let picked = pick_images();
                if picked.len() > 1 {
                    s.send_album(id, &picked);
                } else if let Some(p) = picked.first() {
                    s.send_photo(id, p, "");
                }
            }
        }
    });
    ui.on_attach_file({
        let (s, weak) = (session.clone(), ui.as_weak());
        move || {
            let Some(ui) = weak.upgrade() else { return };
            if let (Ok(id), Some(p)) = (ui.get_open_id().parse::<i64>(), pick_file(false)) {
                s.send_file(id, &p, "");
            }
        }
    });
    ui.on_open_media({
        let s = session.clone();
        move |fid| {
            if let Ok(id) = fid.parse::<i64>() {
                s.open_media(id);
            }
        }
    });
    ui.on_search_chats({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |q| {
            with_state(|st| st.chat_query = q.to_string());
            if let Some(ui) = weak.upgrade() {
                refresh_chats(&ui, &s);
            }
        }
    });
    ui.on_search_chat({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |q| {
            with_state(|st| st.msg_query = q.to_string());
            if let Some(ui) = weak.upgrade() {
                if let Ok(id) = ui.get_open_id().parse::<i64>() {
                    s.search_in_chat(id, &q);
                }
                refresh_messages(&ui, &s);
            }
        }
    });
    ui.on_call({
        let weak = ui.as_weak();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_toast(tr(lang(), Key::call_unavailable).into());
            }
        }
    });
    ui.on_dismiss_toast({
        let weak = ui.as_weak();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_toast("".into());
            }
        }
    });
    ui.on_set_theme({
        let weak = ui.as_weak();
        move |id| {
            with_state(|st| {
                st.settings.theme = id.to_string();
                st.settings.save(&st.data_dir);
            });
            if let Some(ui) = weak.upgrade() {
                apply_theme(&ui, &with_state(|st| current_theme(&st.settings)));
            }
        }
    });
    ui.on_set_lang({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |code| {
            let l = Lang::from_code(&code);
            with_state(|st| {
                st.settings.lang = l;
                st.settings.save(&st.data_dir);
            });
            if let Some(ui) = weak.upgrade() {
                apply_strings(&ui, l);
                refresh_chats(&ui, &s);
                refresh_messages(&ui, &s);
                refresh_header(&ui, &s);
            }
        }
    });
    ui.on_set_notifications(|on| {
        with_state(|st| {
            st.settings.notifications = on;
            st.settings.save(&st.data_dir);
        })
    });
    ui.on_set_enter_to_send({
        let weak = ui.as_weak();
        move |on| {
            with_state(|st| {
                st.settings.enter_to_send = on;
                st.settings.save(&st.data_dir);
            });
            if let Some(ui) = weak.upgrade() {
                ui.set_enter_to_send(on);
            }
        }
    });

    // Events arrive on a worker thread; UI updates hop onto the UI thread.
    let weak = ui.as_weak();
    std::thread::Builder::new()
        .name("ui-events".into())
        .spawn(move || {
            for ev in events {
                let s = session.clone();
                if weak
                    .upgrade_in_event_loop(move |ui| apply(&ui, &s, ev))
                    .is_err()
                {
                    break; // window closed
                }
            }
        })
        .expect("spawn ui-events");

    // Animation clock: advances GIF / WebP / video frames of the playing messages.
    let anim_timer = slint::Timer::default();
    {
        let weak = ui.as_weak();
        anim_timer.start(
            slint::TimerMode::Repeated,
            std::time::Duration::from_millis(40),
            move || {
                if let Some(ui) = weak.upgrade() {
                    anim::tick(&ui);
                }
            },
        );
    }
    // Tray icon: closing the window keeps the app running when "background" is on.
    {
        let l = lang();
        let weak = ui.as_weak();
        tray::start(
            "Cloudora",
            tr(l, Key::tray_open),
            tr(l, Key::tray_quit),
            move |ev| {
                let _ = weak.upgrade_in_event_loop(move |ui| match ev {
                    tray::TrayEvent::Open => {
                        let _ = ui.show();
                    }
                    tray::TrayEvent::Quit => {
                        let _ = slint::quit_event_loop();
                    }
                });
            },
        );
        ui.window().on_close_requested(|| {
            if with_state(|st| st.settings.background) {
                slint::CloseRequestResponse::HideWindow
            } else {
                let _ = slint::quit_event_loop();
                slint::CloseRequestResponse::HideWindow
            }
        });
    }
    if !with_state(|st| st.settings.start_hidden) {
        ui.show()?;
    }
    let result = slint::run_event_loop_until_quit();
    drop(anim_timer);
    result
}

fn with_state_init(state: State) {
    STATE.with(|s| *s.borrow_mut() = Some(state));
}

fn apply(ui: &MainWindow, s: &Session, ev: Event) {
    let l = lang();
    match ev {
        Event::Auth(state) => {
            ui.set_notice("".into());
            match state {
                AuthState::WaitPhone => ui.set_screen(1),
                AuthState::WaitCode { phone } => {
                    ui.set_sub_text(tr1(l, Key::code_sub, &phone).into());
                    ui.set_screen(2);
                }
                AuthState::WaitPassword { hint } => {
                    let h = if hint.is_empty() {
                        String::new()
                    } else {
                        tr1(l, Key::hint_prefix, &hint)
                    };
                    ui.set_sub_text(h.into());
                    ui.set_screen(3);
                }
                AuthState::WaitQr { link } => match qr_image(&link, ui) {
                    Some(img) => {
                        ui.set_qr_image(img);
                        ui.set_screen(6);
                    }
                    None => ui.set_screen(1),
                },
                AuthState::Ready => {
                    ui.set_screen(4);
                    refresh_chats(ui, s);
                }
                AuthState::WaitRegistration => fatal(ui, Key::no_account),
                AuthState::Other(_) => fatal(ui, Key::unsupported_login),
                AuthState::Closed | AuthState::LoggingOut | AuthState::Closing => ui.set_screen(0),
                AuthState::WaitParameters => {}
            }
        }
        Event::Contacts => {
            let prefix = match with_state(|st| st.sheet_kind) {
                4 => "grp",
                5 => "sec",
                _ => "new",
            };
            let items: Vec<_> = s.with_store(|st| {
                st.contacts()
                    .iter()
                    .map(|(id, name)| item(name, &format!("{prefix}:{id}")))
                    .collect()
            });
            if items.is_empty() {
                ui.set_toast(tr(l, Key::no_contacts).into());
            } else {
                show_sheet(ui, tr(l, Key::new_chat), items);
            }
        }
        Event::ChatReady(id) => {
            ui.set_sheet_open(false);
            if id != 0 {
                open_chat_ui(ui, s, id);
            }
        }
        Event::Info { title, body } => {
            let title = if title == "Translation" {
                tr(l, Key::translation).to_string()
            } else if let Ok(n) = title.parse::<i64>() {
                tr1(l, Key::members, &n.to_string())
            } else {
                title
            };
            let mut items: Vec<_> = if body.starts_with("https://") {
                vec![item(&body, &format!("openurl:{body}"))]
            } else {
                body.lines().map(|line| item(line, "noop")).collect()
            };
            if items.is_empty() {
                items.push(item(tr(l, Key::not_found), "noop"));
            }
            show_sheet(ui, &title, items);
        }
        Event::Members { chat_id, list } => {
            let items: Vec<_> = list
                .iter()
                .take(50)
                .map(|(u, n)| danger(n, &format!("ban:{chat_id}:{u}")))
                .collect();
            show_sheet(ui, tr(l, Key::remove_member), items);
        }
        Event::Found(list) => {
            if list.is_empty() {
                ui.set_toast(tr(l, Key::not_found).into());
            } else {
                let items: Vec<_> = list
                    .iter()
                    .take(40)
                    .map(|(id, t)| item(t, &format!("open:{id}")))
                    .collect();
                show_sheet(ui, tr(l, Key::search_public), items);
            }
        }
        Event::Account => {
            let kind = with_state(|st| st.sheet_kind);
            if ui.get_sheet_open() && kind != 0 {
                render_account_sheet(ui, s, kind);
            }
        }
        Event::Chats => {
            let name = s.with_store(|st| st.me_name().to_string());
            if !name.is_empty() {
                let (base, acc) = with_state(|st| (st.data_dir.clone(), st.account));
                accounts::set_label(&base, acc, &name);
            }
            refresh_status(ui, s);
            refresh_profile(ui, s);
            refresh_chats(ui, s);
            refresh_header(ui, s);
        }
        Event::Messages => {
            refresh_messages(ui, s);
            refresh_header(ui, s);
            if with_state(|st| st.settings.read_receipts) {
                if let Ok(id) = ui.get_open_id().parse::<i64>() {
                    s.mark_read(id);
                }
            }
        }
        Event::Error(key) => {
            let text = tr(l, key);
            ui.set_notice(text.into());
            if ui.get_screen() == 4 {
                ui.set_toast(text.into());
            }
        }
        Event::Notify { title, body } => {
            let show = with_state(|st| {
                st.settings.notifications
                    && !ctext::matches_words(&st.settings.mute_words, &format!("{title} {body}"))
            });
            if show {
                notify::toast(&title, &body);
            }
        }
        Event::OpenPath(p) => notify::open_path(Path::new(&p)),
        Event::CopyText(t) => {
            notify::copy_text(&t);
            ui.set_toast(tr(lang(), Key::copied).into());
        }
        Event::Story {
            title,
            index,
            count,
            caption,
            video,
            path,
            ..
        } => {
            if path.is_empty() {
                ui.set_toast(tr(lang(), Key::unsupported_story).into());
            } else if video {
                notify::open_path(Path::new(&path));
            } else if let Some(img) = load_image(&path, 1600) {
                ui.set_viewer_image(img);
                ui.set_viewer_scale(1.0);
                ui.set_viewer_x(0.0);
                ui.set_viewer_y(0.0);
                ui.set_viewer_open(true);
            }
            let cap = if caption.is_empty() {
                String::new()
            } else {
                format!(" – {caption}")
            };
            ui.set_toast(format!("{title} {}/{count}{cap}", index + 1).into());
        }
    }
}
