//! Glue: owns the TDLib client, runs login, keeps the [`Store`] current and
//! tells the UI what changed. The UI never touches JSON.

use crate::auth::{self, AuthState};
use crate::client::Client;
use crate::config::{self, Config};
use crate::i18n::{error_key, Key};
use crate::json::Json;
use crate::model::{Change, ChatKind, Details, Store};
use crate::transport::Transport;
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Debug, Clone, PartialEq)]
pub enum Event {
    Auth(AuthState),
    Chats,
    Messages,
    /// A user-presentable problem (wrong code, send failure, ...).
    Error(Key),
    /// An incoming message in a chat that is not open (desktop notification).
    Notify {
        title: String,
        body: String,
    },
    /// A requested file finished downloading; open it with the default app.
    OpenPath(String),
}

pub struct Session {
    client: Arc<Client>,
    store: Arc<Mutex<Store>>,
    events: Sender<Event>,
}

const CALL_TIMEOUT: Duration = Duration::from_secs(30);

fn input_text(text: &str) -> Json {
    Json::obj([("@type", "formattedText".into()), ("text", text.into())])
}

fn local_file(path: &str) -> Json {
    Json::obj([("@type", "inputFileLocal".into()), ("path", path.into())])
}

fn td_user_name_json(user: &Json) -> Json {
    Json::obj([("@type", "updateUser".into()), ("user", user.clone())])
}

fn username_of(v: &Json) -> String {
    let u = v.at(&["usernames", "editable_username"]).str_or("");
    if u.is_empty() {
        String::new()
    } else {
        format!("@{u}")
    }
}

impl Session {
    pub fn start(cfg: Config, transport: Arc<dyn Transport>) -> (Session, Receiver<Event>) {
        let (client, updates) = Client::start(transport);
        let client = Arc::new(client);
        let store = Arc::new(Mutex::new(Store::new()));
        let (etx, erx) = mpsc::channel();

        // Quiet TDLib: its default log is chatty (and costs I/O).
        let _ = client.execute(&Json::obj([
            ("@type", "setLogVerbosityLevel".into()),
            ("new_verbosity_level", 1.into()),
        ]));

        {
            let (client, store, etx) = (client.clone(), store.clone(), etx.clone());
            std::thread::Builder::new()
                .name("session".into())
                .spawn(move || pump(cfg, client, store, updates, etx))
                .expect("spawn session");
        }
        (
            Session {
                client,
                store,
                events: etx,
            },
            erx,
        )
    }

    /// Read access for the UI (keep the closure short; it holds a lock).
    pub fn with_store<R>(&self, f: impl FnOnce(&Store) -> R) -> R {
        f(&self.store.lock().unwrap())
    }

    /// Runs a request in the background; failures become `Event::Error`.
    fn run(&self, req: Json) {
        let (client, events) = (self.client.clone(), self.events.clone());
        std::thread::spawn(move || {
            if let Err(e) = client.call(req, CALL_TIMEOUT) {
                let _ = events.send(Event::Error(error_key(e.code, &e.message)));
            }
        });
    }

    pub fn submit_phone(&self, phone: &str) {
        self.run(auth::phone_request(phone));
    }
    pub fn submit_code(&self, code: &str) {
        self.run(auth::code_request(code));
    }
    pub fn submit_password(&self, password: &str) {
        self.run(auth::password_request(password));
    }
    /// Switches the login screen to the QR flow.
    pub fn request_qr(&self) {
        self.run(auth::qr_request());
    }
    pub fn log_out(&self) {
        self.run(auth::log_out_request());
    }

    /// Opens a chat: tells TDLib (so it syncs and marks read), loads the
    /// latest messages and the header details.
    pub fn open_chat(&self, chat_id: i64) {
        self.store.lock().unwrap().set_open(Some(chat_id));
        let _ = self.events.send(Event::Messages);
        self.client.send(Json::obj([
            ("@type", "openChat".into()),
            ("chat_id", chat_id.into()),
        ]));
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || {
            // TDLib may answer with fewer messages the first time while it
            // syncs; a second request returns the rest.
            for _ in 0..2 {
                let req = Json::obj([
                    ("@type", "getChatHistory".into()),
                    ("chat_id", chat_id.into()),
                    ("from_message_id", 0.into()),
                    ("offset", 0.into()),
                    ("limit", 40.into()),
                    ("only_local", false.into()),
                ]);
                match client.call(req, CALL_TIMEOUT) {
                    Ok(reply) => {
                        let n = reply.get("messages").as_array().len();
                        let ch = store.lock().unwrap().set_history(chat_id, &reply);
                        if ch != Change::None {
                            let _ = events.send(Event::Messages);
                        }
                        if n >= 2 {
                            break;
                        }
                    }
                    Err(e) => {
                        let _ = events.send(Event::Error(error_key(e.code, &e.message)));
                        break;
                    }
                }
            }
            queue_downloads(&client, &store);
            fetch_details(&client, &store, &events, chat_id);
        });
    }

    pub fn close_chat(&self) {
        let id = self.store.lock().unwrap().open_chat();
        if let Some(id) = id {
            self.client.send(Json::obj([
                ("@type", "closeChat".into()),
                ("chat_id", id.into()),
            ]));
        }
        self.store.lock().unwrap().set_open(None);
        let _ = self.events.send(Event::Messages);
    }

    pub fn send_text(&self, chat_id: i64, text: &str) {
        let text = text.trim();
        if text.is_empty() {
            return;
        }
        self.send_content(
            chat_id,
            Json::obj([
                ("@type", "inputMessageText".into()),
                ("text", input_text(text)),
            ]),
        );
    }

    /// Sends a local image as a photo (compressed by Telegram).
    pub fn send_photo(&self, chat_id: i64, path: &str, caption: &str) {
        self.send_content(
            chat_id,
            Json::obj([
                ("@type", "inputMessagePhoto".into()),
                ("photo", local_file(path)),
                ("caption", input_text(caption.trim())),
            ]),
        );
    }

    /// Sends any local file as a document (original quality).
    pub fn send_file(&self, chat_id: i64, path: &str, caption: &str) {
        self.send_content(
            chat_id,
            Json::obj([
                ("@type", "inputMessageDocument".into()),
                ("document", local_file(path)),
                ("caption", input_text(caption.trim())),
            ]),
        );
    }

    fn send_content(&self, chat_id: i64, content: Json) {
        self.run(Json::obj([
            ("@type", "sendMessage".into()),
            ("chat_id", chat_id.into()),
            ("input_message_content", content),
        ]));
    }

    /// Searches the open chat's history on the server.
    pub fn search_in_chat(&self, chat_id: i64, query: &str) {
        let q = query.trim().to_string();
        if q.is_empty() {
            self.store.lock().unwrap().clear_search();
            let _ = self.events.send(Event::Messages);
            return;
        }
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || {
            let req = Json::obj([
                ("@type", "searchChatMessages".into()),
                ("chat_id", chat_id.into()),
                ("query", q.as_str().into()),
                ("from_message_id", 0.into()),
                ("offset", 0.into()),
                ("limit", 50.into()),
            ]);
            match client.call(req, CALL_TIMEOUT) {
                Ok(reply) => {
                    store.lock().unwrap().set_search_reply(chat_id, &reply);
                    let _ = events.send(Event::Messages);
                }
                Err(e) => {
                    let _ = events.send(Event::Error(error_key(e.code, &e.message)));
                }
            }
        });
    }

    pub fn clear_search(&self) {
        self.store.lock().unwrap().clear_search();
        let _ = self.events.send(Event::Messages);
    }

    /// Opens an attachment: now if downloaded, otherwise after the download.
    pub fn open_media(&self, file_id: i64) {
        let ready = self.store.lock().unwrap().request_open(file_id);
        match ready {
            Some(path) => {
                let _ = self.events.send(Event::OpenPath(path));
            }
            None => download(&self.client, file_id, 32),
        }
    }

    /// Marks the newest messages of the open chat as read.
    pub fn mark_read(&self, chat_id: i64) {
        let ids: Vec<Json> = self.with_store(|s| {
            s.messages()
                .iter()
                .rev()
                .take(20)
                .filter(|m| !m.outgoing && m.id > 0)
                .map(|m| Json::Int(m.id))
                .collect()
        });
        if ids.is_empty() {
            return;
        }
        self.client.send(Json::obj([
            ("@type", "viewMessages".into()),
            ("chat_id", chat_id.into()),
            ("message_ids", ids.into()),
            ("force_read", true.into()),
        ]));
    }
}

fn download(client: &Client, file_id: i64, priority: i32) {
    client.send(Json::obj([
        ("@type", "downloadFile".into()),
        ("file_id", file_id.into()),
        ("priority", priority.into()),
        ("offset", 0.into()),
        ("limit", 0.into()),
        ("synchronous", false.into()),
    ]));
}

fn queue_downloads(client: &Client, store: &Mutex<Store>) {
    let ids = store.lock().unwrap().pending_downloads();
    for id in ids {
        download(client, id, 1);
    }
}

/// Member count, username, bio/description for the header and the info panel.
fn fetch_details(client: &Client, store: &Mutex<Store>, events: &Sender<Event>, chat_id: i64) {
    let kind = store.lock().unwrap().chat(chat_id).map(|c| c.kind);
    let call = |t: &str, k: &str, id: i64| {
        client
            .call(
                Json::obj([("@type", t.into()), (k, id.into())]),
                CALL_TIMEOUT,
            )
            .ok()
    };
    let mut details = Details::default();
    match kind {
        Some(ChatKind::Private(uid)) => {
            if let Some(u) = call("getUser", "user_id", uid) {
                details.username = username_of(&u);
                details.phone = u.get("phone_number").str_or("").to_string();
                store.lock().unwrap().apply(&td_user_name_json(&u));
            }
            if let Some(f) = call("getUserFullInfo", "user_id", uid) {
                // `bio` is a plain string in older TDLib, formattedText in newer.
                let b = f.get("bio");
                details.description = b
                    .at(&["text"])
                    .as_str()
                    .or_else(|| b.as_str())
                    .unwrap_or("")
                    .to_string();
            }
        }
        Some(ChatKind::Basic(id)) => {
            if let Some(g) = call("getBasicGroup", "basic_group_id", id) {
                store
                    .lock()
                    .unwrap()
                    .set_member_count(chat_id, g.get("member_count").as_i64().unwrap_or(0));
            }
            if let Some(f) = call("getBasicGroupFullInfo", "basic_group_id", id) {
                details.description = f.get("description").str_or("").to_string();
            }
        }
        Some(ChatKind::Super { id, .. }) => {
            if let Some(g) = call("getSupergroup", "supergroup_id", id) {
                store
                    .lock()
                    .unwrap()
                    .set_member_count(chat_id, g.get("member_count").as_i64().unwrap_or(0));
                details.username = username_of(&g);
            }
            if let Some(f) = call("getSupergroupFullInfo", "supergroup_id", id) {
                details.description = f.get("description").str_or("").to_string();
            }
        }
        _ => {}
    }
    store.lock().unwrap().set_details(chat_id, details);
    let _ = events.send(Event::Messages);
}

fn pump(
    cfg: Config,
    client: Arc<Client>,
    store: Arc<Mutex<Store>>,
    updates: Receiver<Json>,
    events: Sender<Event>,
) {
    let key = config::load_or_create_key(&cfg.data_dir).unwrap_or_default();
    while let Ok(first) = updates.recv() {
        // Drain whatever else is queued so one redraw covers a burst of updates.
        let mut batch = vec![first];
        while let Ok(u) = updates.try_recv() {
            batch.push(u);
            if batch.len() >= 256 {
                break;
            }
        }
        for u in &batch {
            if u.kind() == "updateAuthorizationState" {
                let state = AuthState::parse(u.get("authorization_state"));
                on_auth(&cfg, &key, &client, &state);
                let _ = events.send(Event::Auth(state));
            }
        }
        let (change, notices, opens, downloads) = {
            let mut st = store.lock().unwrap();
            let notices: Vec<(String, String)> =
                batch.iter().filter_map(|u| st.notice_for(u)).collect();
            let change = st.apply_all(&batch);
            let opens = st.take_ready_opens();
            let downloads = st.pending_downloads();
            (change, notices, opens, downloads)
        };
        for id in downloads {
            download(&client, id, 1);
        }
        for (title, body) in notices {
            let _ = events.send(Event::Notify { title, body });
        }
        for p in opens {
            let _ = events.send(Event::OpenPath(p));
        }
        match change {
            Change::None => {}
            Change::Chats => {
                let _ = events.send(Event::Chats);
            }
            Change::Messages => {
                let _ = events.send(Event::Messages);
            }
            Change::Both => {
                let _ = events.send(Event::Chats);
                let _ = events.send(Event::Messages);
            }
        }
    }
}

fn on_auth(cfg: &Config, key: &str, client: &Arc<Client>, state: &AuthState) {
    match state {
        AuthState::WaitParameters => client.send(cfg.parameters_request(key)),
        AuthState::Ready => {
            let c = client.clone();
            std::thread::spawn(move || {
                let _ = c.call(Json::obj([("@type", "getMe".into())]), CALL_TIMEOUT);
                // "404 not found" just means everything is already loaded.
                let _ = c.call(
                    Json::obj([
                        ("@type", "loadChats".into()),
                        ("chat_list", Json::obj([("@type", "chatListMain".into())])),
                        ("limit", 100.into()),
                    ]),
                    CALL_TIMEOUT,
                );
            });
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::client::tests::Fake;

    fn cfg() -> Config {
        Config {
            api_id: 9,
            api_hash: "hash".into(),
            data_dir: std::env::temp_dir().join(format!("cloudora-sess-{}", std::process::id())),
            language: "en".into(),
            app_version: "t".into(),
        }
    }

    fn wait<T>(rx: &Receiver<T>) -> T {
        rx.recv_timeout(Duration::from_secs(3)).expect("event")
    }

    fn sent(f: &Fake) -> String {
        f.sent.lock().unwrap().join("\n")
    }

    #[test]
    fn login_flow_sends_parameters_then_phone_and_reports_states() {
        let f = Fake::new();
        let (s, ev) = Session::start(cfg(), f.clone());
        f.push(r#"{"@type":"updateAuthorizationState","authorization_state":{"@type":"authorizationStateWaitTdlibParameters"}}"#);
        assert_eq!(wait(&ev), Event::Auth(AuthState::WaitParameters));
        f.push(r#"{"@type":"updateAuthorizationState","authorization_state":{"@type":"authorizationStateWaitPhoneNumber"}}"#);
        assert_eq!(wait(&ev), Event::Auth(AuthState::WaitPhone));
        s.submit_phone(" +8801700000000 ");
        std::thread::sleep(Duration::from_millis(150));
        let all = sent(&f);
        assert!(all.contains("setTdlibParameters"), "{all}");
        assert!(all.contains(r#""api_hash":"hash""#));
        assert!(all.contains(r#""phone_number":"+8801700000000""#));
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn qr_request_and_link_state() {
        let f = Fake::new();
        let (s, ev) = Session::start(cfg(), f.clone());
        s.request_qr();
        std::thread::sleep(Duration::from_millis(100));
        assert!(sent(&f).contains("requestQrCodeAuthentication"));
        f.push(r#"{"@type":"updateAuthorizationState","authorization_state":{"@type":"authorizationStateWaitOtherDeviceConfirmation","link":"tg://login?token=abc"}}"#);
        assert_eq!(
            wait(&ev),
            Event::Auth(AuthState::WaitQr {
                link: "tg://login?token=abc".into()
            })
        );
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn chat_updates_reach_store_and_emit_event() {
        let f = Fake::new();
        let (s, ev) = Session::start(cfg(), f.clone());
        f.push(r#"{"@type":"updateNewChat","chat":{"id":4,"title":"Team","positions":[{"list":{"@type":"chatListMain"},"order":"5"}]}}"#);
        assert_eq!(wait(&ev), Event::Chats);
        assert_eq!(s.with_store(|st| st.chat_list().len()), 1);
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn notification_event_for_background_chat() {
        let f = Fake::new();
        let (_s, ev) = Session::start(cfg(), f.clone());
        f.push(r#"{"@type":"updateNewChat","chat":{"id":4,"title":"Team","positions":[{"list":{"@type":"chatListMain"},"order":"5"}]}}"#);
        assert_eq!(wait(&ev), Event::Chats);
        f.push(r#"{"@type":"updateNewMessage","message":{"id":10,"chat_id":4,"date":1,"is_outgoing":false,"sender_id":{"@type":"messageSenderUser","user_id":2},"content":{"@type":"messageText","text":{"text":"hello"}}}}"#);
        assert_eq!(
            wait(&ev),
            Event::Notify {
                title: "Team".into(),
                body: "hello".into()
            }
        );
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn media_and_text_sending_use_the_right_tdlib_types() {
        let f = Fake::new();
        let (s, _ev) = Session::start(cfg(), f.clone());
        s.send_text(1, "   ");
        s.send_text(1, "hello");
        s.send_photo(1, "C:/a.jpg", " hi ");
        s.send_file(1, "C:/b.pdf", "");
        std::thread::sleep(Duration::from_millis(200));
        let all = sent(&f);
        assert_eq!(all.matches("sendMessage").count(), 3, "{all}");
        assert!(all.contains("inputMessageText") && all.contains("hello"));
        assert!(all.contains("inputMessagePhoto") && all.contains(r#""path":"C:/a.jpg""#));
        assert!(all.contains(r#""text":"hi""#), "caption is trimmed");
        assert!(all.contains("inputMessageDocument") && all.contains("C:/b.pdf"));
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn opening_a_file_downloads_then_opens() {
        let f = Fake::new();
        let (s, ev) = Session::start(cfg(), f.clone());
        s.open_media(77);
        std::thread::sleep(Duration::from_millis(100));
        assert!(sent(&f).contains("downloadFile"));
        f.push(r#"{"@type":"updateFile","file":{"id":77,"local":{"path":"/tmp/x.pdf","is_downloading_completed":true}}}"#);
        let mut got = None;
        for _ in 0..4 {
            if let Event::OpenPath(p) = wait(&ev) {
                got = Some(p);
                break;
            }
        }
        assert_eq!(got.as_deref(), Some("/tmp/x.pdf"));
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn empty_search_clears_instead_of_querying() {
        let f = Fake::new();
        let (s, _ev) = Session::start(cfg(), f.clone());
        s.search_in_chat(1, "  ");
        std::thread::sleep(Duration::from_millis(80));
        assert!(!sent(&f).contains("searchChatMessages"));
        s.search_in_chat(1, "needle");
        std::thread::sleep(Duration::from_millis(100));
        assert!(sent(&f).contains("searchChatMessages"));
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }
}
