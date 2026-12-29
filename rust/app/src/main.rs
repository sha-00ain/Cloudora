// No console window in release builds on Windows.
#![cfg_attr(all(not(debug_assertions), windows), windows_subsystem = "windows")]

use cloudora_core::auth::AuthState;
use cloudora_core::config::{default_data_dir, Config};
use cloudora_core::i18n::{tr, tr1, Key, Lang};
use cloudora_core::model::{ChatKind, MediaKind, Message};
use cloudora_core::notify;
use cloudora_core::qr;
use cloudora_core::session::{Event, Session};
use cloudora_core::settings::Settings;
use cloudora_core::theme::{self, Theme as CoreTheme};
use cloudora_core::timefmt::{local_offset, now_unix};
use cloudora_core::transport::TdJson;
use cloudora_core::view;
use slint::{
    Color, ComponentHandle, Image, ModelRc, Rgba8Pixel, SharedPixelBuffer, SharedString, VecModel,
};
use std::cell::RefCell;
use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;

slint::include_modules!();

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
    let (l, query) = with_state(|st| (st.settings.lang, st.chat_query.clone()));
    let (now, off) = (now_unix(), local_offset(now_unix()));
    let rows: Vec<ChatRow> = s.with_store(|st| {
        st.search_chats(&query)
            .into_iter()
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
                    initial: initial(&c.title),
                    has_avatar: avatar.is_some(),
                    avatar: avatar.unwrap_or_default(),
                }
            })
            .collect()
    });
    ui.set_chats(ModelRc::new(VecModel::from(rows)));
}

fn message_row(st: &cloudora_core::model::Store, m: &Message, l: Lang, off: i64) -> MsgRow {
    let kind = match m.media.kind {
        MediaKind::None => 0,
        MediaKind::Photo => 1,
        MediaKind::Video => 2,
        MediaKind::File => 3,
        MediaKind::Voice => 4,
        MediaKind::Sticker => 5,
    };
    let path = st.media_path(&m.media);
    let img = if m.media.kind == MediaKind::Photo {
        photo_image(&path)
    } else {
        None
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
        } else {
            m.text.as_str().into()
        },
        time: cloudora_core::timefmt::clock(m.date, off).into(),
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
    let (now, off) = (now_unix(), local_offset(now_unix()));
    let rows: Vec<MsgRow> = s.with_store(|st| {
        let list: &[Message] = if query.trim().is_empty() {
            st.messages()
        } else {
            st.search_results()
        };
        let mut out = Vec::with_capacity(list.len() + 8);
        let mut prev = 0i64;
        for m in list {
            if prev == 0 || view::different_day(prev, m.date, off) {
                out.push(MsgRow {
                    kind: 9,
                    text: view::day_label(l, m.date, now, off).into(),
                    time: SharedString::new(),
                    sender: SharedString::new(),
                    outgoing: false,
                    pending: false,
                    img: Image::default(),
                    has_img: false,
                    aspect: 0.0,
                    fname: SharedString::new(),
                    fsize: SharedString::new(),
                    fid: SharedString::new(),
                });
            }
            prev = m.date;
            out.push(message_row(st, m, l, off));
        }
        out
    });
    ui.set_messages(ModelRc::new(VecModel::from(rows)));
    ui.set_scroll_tick(ui.get_scroll_tick().wrapping_add(1));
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

fn pick_file(images_only: bool) -> Option<String> {
    let mut d = rfd::FileDialog::new();
    if images_only {
        d = d.add_filter("Images", &["jpg", "jpeg", "png", "webp", "gif", "bmp"]);
    }
    d.pick_file().map(|p| p.to_string_lossy().into_owned())
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = MainWindow::new()?;

    let data_dir = default_data_dir();
    let settings = Settings::load(&data_dir);
    with_state_init(State {
        settings: settings.clone(),
        data_dir: data_dir.clone(),
        chat_query: String::new(),
        msg_query: String::new(),
        avatars: HashMap::new(),
        photos: Vec::new(),
    });
    apply_theme(&ui, theme::find(&settings.theme));
    apply_strings(&ui, settings.lang);
    ui.set_notifications_on(settings.notifications);
    ui.set_enter_to_send(settings.enter_to_send);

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
        data_dir,
        language: settings.lang.code().into(),
        app_version: env!("CARGO_PKG_VERSION").into(),
    };
    let (session, events) = Session::start(cfg, Arc::new(td));
    let session = Arc::new(session);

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
            with_state(|st| st.msg_query.clear());
            s.open_chat(cid);
            if let Some(ui) = weak.upgrade() {
                ui.set_open_id(id);
                ui.set_chat_open(true);
                ui.set_info_open(false);
                ui.set_chat_search_open(false);
                refresh_header(&ui, &s);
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
            }
        }
    });
    ui.on_send({
        let (s, weak) = (session.clone(), ui.as_weak());
        move |text| {
            if let Some(ui) = weak.upgrade() {
                if let Ok(id) = ui.get_open_id().parse::<i64>() {
                    s.send_text(id, &text);
                }
            }
        }
    });
    ui.on_attach_photo({
        let (s, weak) = (session.clone(), ui.as_weak());
        move || {
            let Some(ui) = weak.upgrade() else { return };
            if let (Ok(id), Some(p)) = (ui.get_open_id().parse::<i64>(), pick_file(true)) {
                s.send_photo(id, &p, "");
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
                apply_theme(&ui, theme::find(&id));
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

    ui.run()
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
        Event::Chats => {
            refresh_chats(ui, s);
            refresh_header(ui, s);
        }
        Event::Messages => {
            refresh_messages(ui, s);
            refresh_header(ui, s);
            if let Ok(id) = ui.get_open_id().parse::<i64>() {
                s.mark_read(id);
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
            if with_state(|st| st.settings.notifications) {
                notify::toast(&title, &body);
            }
        }
        Event::OpenPath(p) => notify::open_path(Path::new(&p)),
    }
}
