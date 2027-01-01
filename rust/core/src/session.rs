//! Glue: owns the TDLib client, runs login, keeps the [`Store`] current and
//! tells the UI what changed. The UI never touches JSON.

use crate::auth::{self, AuthState};
use crate::client::Client;
use crate::config::{self, Config};
use crate::export;
use crate::i18n::{error_key, Key};
use crate::json::Json;
use crate::model::{ActiveSession, Audience, Change, ChatKind, Details, Store};
use crate::proxy::{self, ProxyKind};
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
    /// Contacts finished loading.
    Contacts,
    /// A chat the user asked to start is ready to open.
    ChatReady(i64),
    /// Sessions, storage, privacy or blocked-user data changed (settings screens).
    Account,
    /// A text answer to show in a dialog (translation, invite link, member list, export result).
    Info {
        title: String,
        body: String,
    },
    /// Public chats found by a search: (chat id, title).
    Found(Vec<(i64, String)>),
    /// Text the UI should put on the clipboard.
    CopyText(String),
    /// A story is ready to show (photo, or a video file to hand to the system player).
    Story {
        chat_id: i64,
        title: String,
        index: usize,
        count: usize,
        caption: String,
        video: bool,
        path: String,
    },
    /// Members of a group, for admin actions.
    Members {
        chat_id: i64,
        list: Vec<(i64, String)>,
    },
}

pub struct Session {
    client: Arc<Client>,
    store: Arc<Mutex<Store>>,
    events: Sender<Event>,
}

const CALL_TIMEOUT: Duration = Duration::from_secs(30);

/// Order matches `Store::privacy()`: last seen, profile photo, calls, forwarded-message link.
pub const PRIVACY_SETTINGS: [&str; 4] = [
    "userPrivacySettingShowStatus",
    "userPrivacySettingShowProfilePhoto",
    "userPrivacySettingAllowCalls",
    "userPrivacySettingShowLinkInForwardedMessages",
];

/// First rule decides: allow-all, allow-contacts, otherwise nobody.
fn audience_of(rules: &Json) -> Audience {
    for r in rules.get("rules").as_array() {
        match r.kind() {
            "userPrivacySettingRuleAllowAll" => return Audience::Everybody,
            "userPrivacySettingRuleAllowContacts" => return Audience::Contacts,
            "userPrivacySettingRuleRestrictAll" => return Audience::Nobody,
            _ => {}
        }
    }
    Audience::Nobody
}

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
        self.load_pinned(chat_id);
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
        self.send_reply(chat_id, text, 0);
    }

    /// Sends text; `reply_to` is a message id of the same chat (0 = plain message).
    pub fn send_reply(&self, chat_id: i64, text: &str, reply_to: i64) {
        let text = text.trim();
        if text.is_empty() {
            return;
        }
        let mut req = Json::obj([
            ("@type", "sendMessage".into()),
            ("chat_id", chat_id.into()),
            (
                "input_message_content",
                Json::obj([
                    ("@type", "inputMessageText".into()),
                    ("text", input_text(text)),
                ]),
            ),
        ]);
        if reply_to != 0 {
            if let Json::Obj(m) = &mut req {
                m.insert(
                    "reply_to".into(),
                    Json::obj([
                        ("@type", "inputMessageReplyToMessage".into()),
                        ("message_id", reply_to.into()),
                    ]),
                );
            }
        }
        self.run(req);
    }

    /// Like `send_reply`, but without a notification sound for the recipient.
    pub fn send_silent(&self, chat_id: i64, text: &str, reply_to: i64) {
        let text = text.trim();
        if text.is_empty() {
            return;
        }
        let mut req = Json::obj([
            ("@type", "sendMessage".into()),
            ("chat_id", chat_id.into()),
            (
                "options",
                Json::obj([
                    ("@type", "messageSendOptions".into()),
                    ("disable_notification", true.into()),
                ]),
            ),
            (
                "input_message_content",
                Json::obj([
                    ("@type", "inputMessageText".into()),
                    ("text", input_text(text)),
                ]),
            ),
        ]);
        if reply_to != 0 {
            if let Json::Obj(m) = &mut req {
                m.insert(
                    "reply_to".into(),
                    Json::obj([
                        ("@type", "inputMessageReplyToMessage".into()),
                        ("message_id", reply_to.into()),
                    ]),
                );
            }
        }
        self.run(req);
    }

    /// Forwards without the "Forwarded from" header (a copy). Telegram refuses it where the chat
    /// forbids forwarding; that error is shown as is.
    pub fn forward_copy(&self, to_chat: i64, from_chat: i64, ids: &[i64]) {
        self.run(Json::obj([
            ("@type", "forwardMessages".into()),
            ("chat_id", to_chat.into()),
            ("from_chat_id", from_chat.into()),
            (
                "message_ids",
                Json::Arr(ids.iter().map(|&i| Json::Int(i)).collect()),
            ),
            ("send_copy", true.into()),
            ("remove_caption", false.into()),
        ]));
    }

    /// Opens the "Saved messages" chat (the private chat with ourselves).
    pub fn open_saved(&self) {
        let me = self.store.lock().unwrap().me;
        if me != 0 {
            self.start_chat(me);
        }
    }

    /// Loads the chats of a folder (folders are not loaded by default).
    pub fn load_folder(&self, folder_id: i64) {
        self.run(Json::obj([
            ("@type", "loadChats".into()),
            (
                "chat_list",
                Json::obj([
                    ("@type", "chatListFolder".into()),
                    ("chat_folder_id", folder_id.into()),
                ]),
            ),
            ("limit", 100.into()),
        ]));
    }

    /// Replaces the text of one of our own messages.
    pub fn edit_text(&self, chat_id: i64, message_id: i64, text: &str) {
        let text = text.trim();
        if text.is_empty() {
            return;
        }
        self.run(Json::obj([
            ("@type", "editMessageText".into()),
            ("chat_id", chat_id.into()),
            ("message_id", message_id.into()),
            (
                "input_message_content",
                Json::obj([
                    ("@type", "inputMessageText".into()),
                    ("text", input_text(text)),
                ]),
            ),
        ]));
    }

    /// `revoke` deletes for everyone when allowed, otherwise only for us.
    pub fn delete_messages(&self, chat_id: i64, ids: &[i64], revoke: bool) {
        self.run(Json::obj([
            ("@type", "deleteMessages".into()),
            ("chat_id", chat_id.into()),
            (
                "message_ids",
                Json::Arr(ids.iter().map(|&i| Json::Int(i)).collect()),
            ),
            ("revoke", revoke.into()),
        ]));
    }

    pub fn forward(&self, to_chat: i64, from_chat: i64, ids: &[i64]) {
        self.run(Json::obj([
            ("@type", "forwardMessages".into()),
            ("chat_id", to_chat.into()),
            ("from_chat_id", from_chat.into()),
            (
                "message_ids",
                Json::Arr(ids.iter().map(|&i| Json::Int(i)).collect()),
            ),
            ("send_copy", false.into()),
            ("remove_caption", false.into()),
        ]));
    }

    /// Adds or removes our emoji reaction.
    pub fn react(&self, chat_id: i64, message_id: i64, emoji: &str, add: bool) {
        let mut req = Json::obj([
            (
                "@type",
                if add {
                    "addMessageReaction"
                } else {
                    "removeMessageReaction"
                }
                .into(),
            ),
            ("chat_id", chat_id.into()),
            ("message_id", message_id.into()),
            (
                "reaction_type",
                Json::obj([
                    ("@type", "reactionTypeEmoji".into()),
                    ("emoji", emoji.into()),
                ]),
            ),
        ]);
        if add {
            if let Json::Obj(m) = &mut req {
                m.insert("is_big".into(), false.into());
                m.insert("update_recent_reactions".into(), true.into());
            }
        }
        self.run(req);
    }

    pub fn set_pinned(&self, chat_id: i64, pinned: bool) {
        self.run(Json::obj([
            ("@type", "toggleChatIsPinned".into()),
            ("chat_list", Json::obj([("@type", "chatListMain".into())])),
            ("chat_id", chat_id.into()),
            ("is_pinned", pinned.into()),
        ]));
    }

    /// Mutes for about a year (Telegram's "forever" is 2^31-1 s) or unmutes.
    pub fn set_muted(&self, chat_id: i64, muted: bool) {
        let mute_for: i64 = if muted { 366 * 24 * 3600 } else { 0 };
        self.run(Json::obj([
            ("@type", "setChatNotificationSettings".into()),
            ("chat_id", chat_id.into()),
            (
                "notification_settings",
                Json::obj([
                    ("@type", "chatNotificationSettings".into()),
                    ("use_default_mute_for", false.into()),
                    ("mute_for", mute_for.into()),
                    ("use_default_sound", true.into()),
                    ("use_default_show_preview", true.into()),
                    ("use_default_mute_stories", true.into()),
                    ("use_default_story_sound", true.into()),
                    ("use_default_show_story_poster", true.into()),
                    (
                        "use_default_disable_pinned_message_notifications",
                        true.into(),
                    ),
                    ("use_default_disable_mention_notifications", true.into()),
                ]),
            ),
        ]));
    }

    pub fn set_archived(&self, chat_id: i64, archived: bool) {
        self.run(Json::obj([
            ("@type", "addChatToList".into()),
            ("chat_id", chat_id.into()),
            (
                "chat_list",
                Json::obj([(
                    "@type",
                    if archived {
                        "chatListArchive"
                    } else {
                        "chatListMain"
                    }
                    .into(),
                )]),
            ),
        ]));
    }

    /// Marks every chat of the main list as read.
    pub fn mark_all_read(&self) {
        self.run(Json::obj([
            ("@type", "readChatList".into()),
            ("chat_list", Json::obj([("@type", "chatListMain".into())])),
        ]));
    }

    /// Sets, changes or (empty `new`) removes the two-step password. `old` is empty when none is set.
    pub fn set_password(&self, old: &str, new: &str, hint: &str) {
        self.run(Json::obj([
            ("@type", "setPassword".into()),
            ("old_password", old.into()),
            ("new_password", new.into()),
            ("new_hint", hint.into()),
            ("set_recovery_email_address", false.into()),
        ]));
    }

    pub fn mark_unread(&self, chat_id: i64) {
        self.run(Json::obj([
            ("@type", "toggleChatIsMarkedAsUnread".into()),
            ("chat_id", chat_id.into()),
            ("is_marked_as_unread", true.into()),
        ]));
    }

    /// Fetches the archive list (it is not loaded by default).
    pub fn load_archive(&self) {
        let c = self.client.clone();
        std::thread::spawn(move || {
            let _ = c.call(
                Json::obj([
                    ("@type", "loadChats".into()),
                    (
                        "chat_list",
                        Json::obj([("@type", "chatListArchive".into())]),
                    ),
                    ("limit", 100.into()),
                ]),
                CALL_TIMEOUT,
            );
        });
    }

    /// Loads one more page of older messages for the open chat.
    pub fn load_older(&self) {
        let (chat, oldest) = {
            let st = self.store.lock().unwrap();
            (st.open_chat(), st.oldest_message_id())
        };
        let (Some(chat_id), Some(from)) = (chat, oldest) else {
            return;
        };
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || {
            let req = Json::obj([
                ("@type", "getChatHistory".into()),
                ("chat_id", chat_id.into()),
                ("from_message_id", from.into()),
                ("offset", 0.into()),
                ("limit", 40.into()),
                ("only_local", false.into()),
            ]);
            if let Ok(reply) = client.call(req, CALL_TIMEOUT) {
                let added = store.lock().unwrap().set_history_older(chat_id, &reply);
                if added > 0 {
                    queue_downloads(&client, &store);
                    let _ = events.send(Event::Messages);
                }
            }
        });
    }

    /// Loads saved contacts (names) for the "new chat" list.
    pub fn load_contacts(&self) {
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || {
            let Ok(reply) = client.call(Json::obj([("@type", "getContacts".into())]), CALL_TIMEOUT)
            else {
                return;
            };
            let mut list = Vec::new();
            for id in reply
                .get("user_ids")
                .as_array()
                .iter()
                .filter_map(Json::as_i64)
                .take(200)
            {
                let r = client.call(
                    Json::obj([("@type", "getUser".into()), ("user_id", id.into())]),
                    CALL_TIMEOUT,
                );
                if let Ok(u) = r {
                    let name = format!(
                        "{} {}",
                        u.get("first_name").str_or(""),
                        u.get("last_name").str_or("")
                    );
                    list.push((id, name.trim().to_string()));
                }
            }
            store.lock().unwrap().set_contacts(list);
            let _ = events.send(Event::Contacts);
        });
    }

    /// Opens (creating if needed) the private chat with a user.
    pub fn start_chat(&self, user_id: i64) {
        let (client, events) = (self.client.clone(), self.events.clone());
        std::thread::spawn(move || {
            let req = Json::obj([
                ("@type", "createPrivateChat".into()),
                ("user_id", user_id.into()),
                ("force", false.into()),
            ]);
            match client.call(req, CALL_TIMEOUT) {
                Ok(chat) => {
                    let _ = events.send(Event::ChatReady(chat.get("id").as_i64().unwrap_or(0)));
                }
                Err(e) => {
                    let _ = events.send(Event::Error(error_key(e.code, &e.message)));
                }
            }
        });
    }

    /// Creates a poll (or a quiz when an option is marked `*`) from `Question | a | b`.
    pub fn send_poll(&self, chat_id: i64, spec: &str) -> bool {
        let Some(p) = crate::poll::parse(spec) else {
            return false;
        };
        let text = |t: &str| Json::obj([("@type", "formattedText".into()), ("text", t.into())]);
        let options: Vec<Json> = p
            .options
            .iter()
            .map(|o| Json::obj([("@type", "inputPollOption".into()), ("text", text(o))]))
            .collect();
        let kind = match p.correct {
            Some(i) => Json::obj([
                ("@type", "inputPollTypeQuiz".into()),
                ("correct_option_id", (i as i64).into()),
            ]),
            None => Json::obj([
                ("@type", "inputPollTypeRegular".into()),
                ("allow_multiple_answers", false.into()),
            ]),
        };
        self.send_content(
            chat_id,
            Json::obj([
                ("@type", "inputMessagePoll".into()),
                ("question", text(&p.question)),
                ("options", options.into()),
                ("is_anonymous", true.into()),
                ("type", kind),
            ]),
        );
        true
    }

    /// Link to a message (public chats and channels); arrives as `Event::CopyText`.
    pub fn message_link(&self, chat_id: i64, message_id: i64) {
        self.query(
            Json::obj([
                ("@type", "getMessageLink".into()),
                ("chat_id", chat_id.into()),
                ("message_id", message_id.into()),
                ("for_album", false.into()),
                ("for_comment", false.into()),
            ]),
            |r, _| {
                let link = r.get("link").str_or("").to_string();
                (!link.is_empty()).then_some(Event::CopyText(link))
            },
        );
    }

    /// Sends an OGG/Opus voice note.
    pub fn send_voice(&self, chat_id: i64, path: &str, seconds: i64) {
        self.run(Json::obj([
            ("@type", "sendMessage".into()),
            ("chat_id", chat_id.into()),
            (
                "input_message_content",
                Json::obj([
                    ("@type", "inputMessageVoiceNote".into()),
                    ("voice_note", local_file(path)),
                    ("duration", seconds.into()),
                ]),
            ),
        ]));
    }

    /// Starts an end-to-end encrypted secret chat (TDLib does the cryptography).
    pub fn start_secret_chat(&self, user_id: i64) {
        let (client, events) = (self.client.clone(), self.events.clone());
        std::thread::spawn(move || {
            let req = Json::obj([
                ("@type", "createNewSecretChat".into()),
                ("user_id", user_id.into()),
            ]);
            match client.call(req, CALL_TIMEOUT) {
                Ok(chat) => {
                    let _ = events.send(Event::ChatReady(chat.get("id").as_i64().unwrap_or(0)));
                }
                Err(e) => {
                    let _ = events.send(Event::Error(error_key(e.code, &e.message)));
                }
            }
        });
    }

    /// Asks TDLib for the contacts' active stories (they arrive as updates).
    pub fn load_stories(&self) {
        self.run(Json::obj([
            ("@type", "loadActiveStories".into()),
            ("story_list", Json::obj([("@type", "storyListMain".into())])),
        ]));
    }

    /// Opens the next unseen story of a chat: fetches it, downloads its picture/video and marks it seen.
    pub fn open_story(&self, chat_id: i64) {
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || {
            let (id, index, count, title) = {
                let st = store.lock().unwrap();
                let Some(sc) = st.stories().iter().find(|s| s.chat_id == chat_id) else {
                    return;
                };
                let Some(id) = sc.next_id() else { return };
                let index = sc.ids.iter().position(|x| *x == id).unwrap_or(0);
                let title = st
                    .chat(chat_id)
                    .map(|c| c.title.clone())
                    .unwrap_or_default();
                (id, index, sc.ids.len(), title)
            };
            let story = match client.call(
                Json::obj([
                    ("@type", "getStory".into()),
                    ("story_poster_chat_id", chat_id.into()),
                    ("story_id", id.into()),
                    ("only_local", false.into()),
                ]),
                CALL_TIMEOUT,
            ) {
                Ok(s) => s,
                Err(e) => {
                    let _ = events.send(Event::Error(error_key(e.code, &e.message)));
                    return;
                }
            };
            let content = story.get("content");
            let (video, file_id) = match content.get("@type").str_or("") {
                "storyContentVideo" => (
                    true,
                    content.at(&["video", "video", "id"]).as_i64().unwrap_or(0),
                ),
                "storyContentPhoto" => {
                    let best = content
                        .at(&["photo", "sizes"])
                        .as_array()
                        .iter()
                        .filter(|s| s.get("width").as_i64().unwrap_or(0) <= 1280)
                        .max_by_key(|s| s.get("width").as_i64().unwrap_or(0));
                    (
                        false,
                        best.and_then(|b| b.at(&["photo", "id"]).as_i64())
                            .unwrap_or(0),
                    )
                }
                _ => (false, 0),
            };
            if file_id == 0 {
                let _ = events.send(Event::Error(Key::unsupported_story));
                return;
            }
            let path = client
                .call(
                    Json::obj([
                        ("@type", "downloadFile".into()),
                        ("file_id", file_id.into()),
                        ("priority", 16.into()),
                        ("offset", 0.into()),
                        ("limit", 0.into()),
                        ("synchronous", true.into()),
                    ]),
                    std::time::Duration::from_secs(120),
                )
                .ok()
                .map(|f| f.at(&["local", "path"]).str_or("").to_string())
                .unwrap_or_default();
            let _ = client.call(
                Json::obj([
                    ("@type", "openStory".into()),
                    ("story_poster_chat_id", chat_id.into()),
                    ("story_id", id.into()),
                ]),
                CALL_TIMEOUT,
            );
            let _ = events.send(Event::Story {
                chat_id,
                title,
                index,
                count,
                caption: story.at(&["caption", "text"]).str_or("").to_string(),
                video,
                path,
            });
        });
    }

    /// Votes in a poll (empty `options` retracts the vote).
    pub fn vote_poll(&self, chat_id: i64, message_id: i64, options: &[i64]) {
        self.run(Json::obj([
            ("@type", "setPollAnswer".into()),
            ("chat_id", chat_id.into()),
            ("message_id", message_id.into()),
            (
                "option_ids",
                Json::Arr(options.iter().map(|&i| Json::Int(i)).collect()),
            ),
        ]));
    }

    /// Runs `work` on a thread, then tells the UI that account data changed.
    fn account_task(&self, work: impl FnOnce(&Client, &Mutex<Store>) + Send + 'static) {
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || {
            work(&client, &store);
            let _ = events.send(Event::Account);
        });
    }

    /// Fetches the list of logged-in devices.
    pub fn load_sessions(&self) {
        self.account_task(|client, store| {
            let Ok(r) = client.call(
                Json::obj([("@type", "getActiveSessions".into())]),
                CALL_TIMEOUT,
            ) else {
                return;
            };
            let list = r
                .get("sessions")
                .as_array()
                .iter()
                .map(|s| ActiveSession {
                    id: s.get("id").as_i64().unwrap_or(0),
                    device: s.get("device_model").str_or("").to_string(),
                    app: format!(
                        "{} {}",
                        s.get("application_name").str_or(""),
                        s.get("application_version").str_or("")
                    )
                    .trim()
                    .to_string(),
                    location: s.get("location").str_or("").to_string(),
                    last_active: s.get("last_active_date").as_i64().unwrap_or(0),
                    current: s.get("is_current").as_bool().unwrap_or(false),
                })
                .collect();
            store.lock().unwrap().set_sessions(list);
        });
    }

    pub fn end_session(&self, session_id: i64) {
        self.run_then_reload(
            Json::obj([
                ("@type", "terminateSession".into()),
                ("session_id", session_id.into()),
            ]),
            Session::load_sessions,
        );
    }

    pub fn end_other_sessions(&self) {
        self.run_then_reload(
            Json::obj([("@type", "terminateAllOtherSessions".into())]),
            Session::load_sessions,
        );
    }

    /// Runs a request, then re-runs a loader so the screen shows the new state.
    fn run_then_reload(&self, req: Json, reload: fn(&Session)) {
        let me = Session {
            client: self.client.clone(),
            store: self.store.clone(),
            events: self.events.clone(),
        };
        std::thread::spawn(move || match me.client.call(req, CALL_TIMEOUT) {
            Ok(_) => reload(&me),
            Err(e) => {
                let _ = me.events.send(Event::Error(error_key(e.code, &e.message)));
            }
        });
    }

    /// Storage used by downloaded files and the database.
    pub fn load_storage(&self) {
        self.account_task(|client, store| {
            let Ok(r) = client.call(
                Json::obj([("@type", "getStorageStatisticsFast".into())]),
                CALL_TIMEOUT,
            ) else {
                return;
            };
            store.lock().unwrap().set_storage(
                r.get("files_size").as_i64().unwrap_or(0),
                r.get("database_size").as_i64().unwrap_or(0),
            );
        });
    }

    /// Deletes every cached download (chats and messages stay on Telegram's servers).
    pub fn clear_cache(&self) {
        self.run_then_reload(
            Json::obj([
                ("@type", "optimizeStorage".into()),
                ("size", 0.into()),
                ("ttl", 0.into()),
                ("count", 0.into()),
                ("immunity_delay", 0.into()),
                ("file_types", Json::Arr(Vec::new())),
                ("chat_ids", Json::Arr(Vec::new())),
                ("exclude_chat_ids", Json::Arr(Vec::new())),
                ("return_deleted_file_statistics", false.into()),
                ("chat_limit", 0.into()),
            ]),
            Session::load_storage,
        );
    }

    /// Who can see last seen / photo / calls / forwarded-message links.
    pub fn load_privacy(&self) {
        self.account_task(|client, store| {
            for (i, setting) in PRIVACY_SETTINGS.iter().enumerate() {
                let req = Json::obj([
                    ("@type", "getUserPrivacySettingRules".into()),
                    ("setting", Json::obj([("@type", (*setting).into())])),
                ]);
                if let Ok(r) = client.call(req, CALL_TIMEOUT) {
                    store.lock().unwrap().set_privacy(i, audience_of(&r));
                }
            }
        });
    }

    pub fn set_privacy(&self, which: usize, who: Audience) {
        let Some(setting) = PRIVACY_SETTINGS.get(which) else {
            return;
        };
        let rule = match who {
            Audience::Everybody => "userPrivacySettingRuleAllowAll",
            Audience::Contacts => "userPrivacySettingRuleAllowContacts",
            Audience::Nobody => "userPrivacySettingRuleRestrictAll",
        };
        self.store.lock().unwrap().set_privacy(which, who);
        self.run(Json::obj([
            ("@type", "setUserPrivacySettingRules".into()),
            ("setting", Json::obj([("@type", (*setting).into())])),
            (
                "rules",
                Json::obj([
                    ("@type", "userPrivacySettingRules".into()),
                    (
                        "rules",
                        Json::Arr(vec![Json::obj([("@type", rule.into())])]),
                    ),
                ]),
            ),
        ]));
    }

    pub fn load_blocked(&self) {
        self.account_task(|client, store| {
            let req = Json::obj([
                ("@type", "getBlockedMessageSenders".into()),
                ("block_list", Json::obj([("@type", "blockListMain".into())])),
                ("offset", 0.into()),
                ("limit", 100.into()),
            ]);
            let Ok(r) = client.call(req, CALL_TIMEOUT) else {
                return;
            };
            let mut list = Vec::new();
            for s in r.get("senders").as_array() {
                if s.kind() != "messageSenderUser" {
                    continue;
                }
                let id = s.get("user_id").as_i64().unwrap_or(0);
                let name = client
                    .call(
                        Json::obj([("@type", "getUser".into()), ("user_id", id.into())]),
                        CALL_TIMEOUT,
                    )
                    .map(|u| {
                        format!(
                            "{} {}",
                            u.get("first_name").str_or(""),
                            u.get("last_name").str_or("")
                        )
                        .trim()
                        .to_string()
                    })
                    .unwrap_or_default();
                list.push((id, name));
            }
            store.lock().unwrap().set_blocked(list);
        });
    }

    pub fn set_blocked(&self, user_id: i64, blocked: bool) {
        let mut req = Json::obj([
            ("@type", "setMessageSenderBlockList".into()),
            (
                "sender_id",
                Json::obj([
                    ("@type", "messageSenderUser".into()),
                    ("user_id", user_id.into()),
                ]),
            ),
        ]);
        if blocked {
            if let Json::Obj(m) = &mut req {
                m.insert(
                    "block_list".into(),
                    Json::obj([("@type", "blockListMain".into())]),
                );
            }
        }
        self.run_then_reload(req, Session::load_blocked);
    }

    /// Runs a request on a thread and lets `f` turn the reply into an event.
    fn query(
        &self,
        req: Json,
        f: impl FnOnce(&Json, &Mutex<Store>) -> Option<Event> + Send + 'static,
    ) {
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || match client.call(req, CALL_TIMEOUT) {
            Ok(reply) => {
                if let Some(ev) = f(&reply, &store) {
                    let _ = events.send(ev);
                }
            }
            Err(e) => {
                let _ = events.send(Event::Error(error_key(e.code, &e.message)));
            }
        });
    }

    /// Pinned message of a chat (shown as a banner).
    pub fn load_pinned(&self, chat_id: i64) {
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || {
            let req = Json::obj([
                ("@type", "getChatPinnedMessage".into()),
                ("chat_id", chat_id.into()),
            ]);
            // An error just means nothing is pinned.
            let reply = client.call(req, CALL_TIMEOUT).unwrap_or(Json::Null);
            if store.lock().unwrap().set_pinned_message(chat_id, &reply) != Change::None {
                let _ = events.send(Event::Messages);
            }
        });
    }

    /// Translates a message with Telegram's own translator.
    pub fn translate(&self, chat_id: i64, message_id: i64, lang_code: &str) {
        self.query(
            Json::obj([
                ("@type", "translateMessageText".into()),
                ("chat_id", chat_id.into()),
                ("message_id", message_id.into()),
                ("to_language_code", lang_code.into()),
            ]),
            |r, _| {
                Some(Event::Info {
                    title: lang_code_title(),
                    body: r.get("text").str_or("").to_string(),
                })
            },
        );
    }

    /// Sends a message at a later time (Unix seconds).
    pub fn send_at(&self, chat_id: i64, text: &str, when: i64) {
        let text = text.trim();
        if text.is_empty() {
            return;
        }
        self.run(Json::obj([
            ("@type", "sendMessage".into()),
            ("chat_id", chat_id.into()),
            (
                "options",
                Json::obj([
                    ("@type", "messageSendOptions".into()),
                    (
                        "scheduling_state",
                        Json::obj([
                            ("@type", "messageSchedulingStateSendAtDate".into()),
                            ("send_date", when.into()),
                        ]),
                    ),
                ]),
            ),
            (
                "input_message_content",
                Json::obj([
                    ("@type", "inputMessageText".into()),
                    ("text", input_text(text)),
                ]),
            ),
        ]));
    }

    /// "Remind me": a scheduled message to Saved messages.
    pub fn remind_me(&self, text: &str, when: i64) {
        let me = self.store.lock().unwrap().me;
        if me != 0 {
            self.send_at(me, text, when);
        }
    }

    pub fn set_my_name(&self, first: &str, last: &str) {
        self.run(Json::obj([
            ("@type", "setName".into()),
            ("first_name", first.trim().into()),
            ("last_name", last.trim().into()),
        ]));
    }

    pub fn set_my_bio(&self, bio: &str) {
        self.run(Json::obj([
            ("@type", "setBio".into()),
            ("bio", bio.trim().into()),
        ]));
    }

    pub fn set_my_username(&self, username: &str) {
        self.run(Json::obj([
            ("@type", "setUsername".into()),
            ("username", username.trim().trim_start_matches('@').into()),
        ]));
    }

    pub fn add_contact(&self, phone: &str, first: &str, last: &str) {
        self.run(Json::obj([
            ("@type", "addContact".into()),
            (
                "contact",
                Json::obj([
                    ("@type", "contact".into()),
                    ("phone_number", phone.trim().into()),
                    ("first_name", first.trim().into()),
                    ("last_name", last.trim().into()),
                    ("user_id", 0.into()),
                ]),
            ),
            ("share_phone_number", false.into()),
        ]));
    }

    pub fn remove_contact(&self, user_id: i64) {
        self.run(Json::obj([
            ("@type", "deleteContacts".into()),
            ("user_ids", Json::Arr(vec![Json::Int(user_id)])),
        ]));
    }

    pub fn leave_chat(&self, chat_id: i64) {
        self.run(Json::obj([
            ("@type", "leaveChat".into()),
            ("chat_id", chat_id.into()),
        ]));
    }

    /// Creates a small group with the given members and opens it.
    pub fn create_group(&self, title: &str, user_ids: &[i64]) {
        self.query(
            Json::obj([
                ("@type", "createNewBasicGroupChat".into()),
                ("title", title.trim().into()),
                (
                    "user_ids",
                    Json::Arr(user_ids.iter().map(|&i| Json::Int(i)).collect()),
                ),
            ]),
            |r, _| {
                let id = r
                    .get("chat_id")
                    .as_i64()
                    .or_else(|| r.get("id").as_i64())
                    .unwrap_or(0);
                (id != 0).then_some(Event::ChatReady(id))
            },
        );
    }

    /// Public channels and groups matching a name.
    pub fn search_public(&self, query: &str) {
        self.query(
            Json::obj([
                ("@type", "searchPublicChats".into()),
                ("query", query.trim().into()),
            ]),
            |r, store| {
                let st = store.lock().unwrap();
                let list = r
                    .get("chat_ids")
                    .as_array()
                    .iter()
                    .filter_map(Json::as_i64)
                    .filter_map(|id| st.chat(id).map(|c| (id, c.title.clone())))
                    .collect();
                Some(Event::Found(list))
            },
        );
    }

    /// Member names of a group or channel (first 50).
    pub fn load_members(&self, chat_id: i64) {
        self.fetch_members(chat_id, false);
    }

    /// Member list as pickable entries (Event::Members) for admin actions.
    /// Removes (bans) a member; `ban == false` lifts the ban so the user can join again.
    pub fn set_member_banned(&self, chat_id: i64, user_id: i64, ban: bool) {
        let status = if ban {
            Json::obj([
                ("@type", "chatMemberStatusBanned".into()),
                ("banned_until_date", 0.into()),
            ])
        } else {
            Json::obj([("@type", "chatMemberStatusLeft".into())])
        };
        self.run(Json::obj([
            ("@type", "setChatMemberStatus".into()),
            ("chat_id", chat_id.into()),
            (
                "member_id",
                Json::obj([
                    ("@type", "messageSenderUser".into()),
                    ("user_id", user_id.into()),
                ]),
            ),
            ("status", status),
        ]));
    }

    pub fn set_chat_title(&self, chat_id: i64, title: &str) {
        self.run(Json::obj([
            ("@type", "setChatTitle".into()),
            ("chat_id", chat_id.into()),
            ("title", title.trim().into()),
        ]));
    }

    /// Sets the profile photo of the signed-in account from a local image.
    pub fn set_profile_photo(&self, path: &str) {
        self.run(Json::obj([
            ("@type", "setProfilePhoto".into()),
            (
                "photo",
                Json::obj([
                    ("@type", "inputChatPhotoStatic".into()),
                    ("photo", local_file(path)),
                ]),
            ),
            ("is_public", false.into()),
        ]));
    }

    /// Sends 2–10 photos as one album.
    pub fn send_album(&self, chat_id: i64, paths: &[String]) {
        let items: Vec<Json> = paths
            .iter()
            .take(10)
            .map(|p| {
                Json::obj([
                    ("@type", "inputMessagePhoto".into()),
                    ("photo", local_file(p)),
                ])
            })
            .collect();
        if items.len() < 2 {
            if let Some(p) = paths.first() {
                self.send_photo(chat_id, p, "");
            }
            return;
        }
        self.run(Json::obj([
            ("@type", "sendMessageAlbum".into()),
            ("chat_id", chat_id.into()),
            ("input_message_contents", items.into()),
        ]));
    }

    pub fn load_admin_members(&self, chat_id: i64) {
        self.fetch_members(chat_id, true);
    }

    fn fetch_members(&self, chat_id: i64, admin: bool) {
        let kind = self.store.lock().unwrap().chat(chat_id).map(|c| c.kind);
        let req = match kind {
            Some(ChatKind::Super { id, .. }) => Json::obj([
                ("@type", "getSupergroupMembers".into()),
                ("supergroup_id", id.into()),
                (
                    "filter",
                    Json::obj([("@type", "supergroupMembersFilterRecent".into())]),
                ),
                ("offset", 0.into()),
                ("limit", 50.into()),
            ]),
            Some(ChatKind::Basic(id)) => Json::obj([
                ("@type", "getBasicGroupFullInfo".into()),
                ("basic_group_id", id.into()),
            ]),
            _ => return,
        };
        self.query(req, move |r, store| {
            let st = store.lock().unwrap();
            if admin {
                let list: Vec<(i64, String)> = r
                    .get("members")
                    .as_array()
                    .iter()
                    .filter_map(|m| m.at(&["member_id", "user_id"]).as_i64())
                    .map(|id| {
                        let n = st.user_name(id);
                        (
                            id,
                            if n.is_empty() {
                                id.to_string()
                            } else {
                                n.to_string()
                            },
                        )
                    })
                    .collect();
                return Some(Event::Members { chat_id, list });
            }
            let names: Vec<String> = r
                .get("members")
                .as_array()
                .iter()
                .filter_map(|m| m.at(&["member_id", "user_id"]).as_i64())
                .map(|id| {
                    let n = st.user_name(id);
                    if n.is_empty() {
                        id.to_string()
                    } else {
                        n.to_string()
                    }
                })
                .collect();
            Some(Event::Info {
                title: format!(
                    "{}",
                    r.get("total_count").as_i64().unwrap_or(names.len() as i64)
                ),
                body: names.join("\n"),
            })
        });
    }

    /// Creates an invite link for a group or channel we administer.
    pub fn invite_link(&self, chat_id: i64) {
        self.query(
            Json::obj([
                ("@type", "createChatInviteLink".into()),
                ("chat_id", chat_id.into()),
                ("name", "".into()),
                ("expiration_date", 0.into()),
                ("member_limit", 0.into()),
                ("creates_join_request", false.into()),
            ]),
            |r, _| {
                Some(Event::Info {
                    title: "Invite link".into(),
                    body: r.get("invite_link").str_or("").to_string(),
                })
            },
        );
    }

    /// Messages disappear after `seconds` (0 = never).
    pub fn set_auto_delete(&self, chat_id: i64, seconds: i64) {
        self.run(Json::obj([
            ("@type", "setChatMessageAutoDeleteTime".into()),
            ("chat_id", chat_id.into()),
            ("message_auto_delete_time", seconds.into()),
        ]));
    }

    /// Adds and enables a proxy from text like `socks5://user:pw@host:1080` or `mtproto://host:443/secret`.
    /// Returns false when the text is not understood.
    pub fn set_proxy(&self, text: &str) -> bool {
        let Some(p) = proxy::parse(text) else {
            return false;
        };
        let kind = match p.kind {
            ProxyKind::Socks5 { user, pass } => Json::obj([
                ("@type", "proxyTypeSocks5".into()),
                ("username", user.into()),
                ("password", pass.into()),
            ]),
            ProxyKind::MtProto { secret } => Json::obj([
                ("@type", "proxyTypeMtproto".into()),
                ("secret", secret.into()),
            ]),
        };
        self.run(Json::obj([
            ("@type", "addProxy".into()),
            ("server", p.host.into()),
            ("port", p.port.into()),
            ("enable", true.into()),
            ("type", kind),
        ]));
        true
    }

    pub fn disable_proxy(&self) {
        self.run(Json::obj([("@type", "disableProxy".into())]));
    }

    /// Keeps server-deleted messages visible (marked) until the app closes.
    pub fn set_data_saver(&self, on: bool) {
        self.store.lock().unwrap().set_data_saver(on);
    }

    pub fn set_video_decoder(&self, on: bool) {
        self.store.lock().unwrap().set_video_decoder(on);
    }

    pub fn set_keep_deleted(&self, on: bool) {
        self.store.lock().unwrap().set_keep_deleted(on);
    }

    /// Writes a whole chat to `path` (`.html` or JSON lines for anything else), page by page so
    /// memory stays flat. Finishes with an `Info` event.
    pub fn export_chat(&self, chat_id: i64, path: String, offset: i64) {
        let (client, store, events) =
            (self.client.clone(), self.store.clone(), self.events.clone());
        std::thread::spawn(move || {
            use std::io::Write;
            let html = path.to_ascii_lowercase().ends_with(".html");
            let title = store
                .lock()
                .unwrap()
                .chat(chat_id)
                .map(|c| c.title.clone())
                .unwrap_or_default();
            let result = (|| -> Result<usize, String> {
                let file = std::fs::File::create(&path).map_err(|e| e.to_string())?;
                let mut w = std::io::BufWriter::new(file);
                if html {
                    w.write_all(export::html_header(&title).as_bytes())
                        .map_err(|e| e.to_string())?;
                }
                let (mut from, mut total) = (0i64, 0usize);
                // Pages arrive newest first; a hard cap keeps a runaway export bounded.
                while total < 200_000 {
                    let req = Json::obj([
                        ("@type", "getChatHistory".into()),
                        ("chat_id", chat_id.into()),
                        ("from_message_id", from.into()),
                        ("offset", 0.into()),
                        ("limit", 100.into()),
                        ("only_local", false.into()),
                    ]);
                    let reply = client.call(req, CALL_TIMEOUT).map_err(|e| e.message)?;
                    let page = reply.get("messages").as_array();
                    if page.is_empty() {
                        break;
                    }
                    let msgs: Vec<crate::model::Message> = page
                        .iter()
                        .filter(|m| !m.is_null())
                        .map(crate::model::parse_message)
                        .collect();
                    let Some(last) = msgs.last() else { break };
                    from = last.id;
                    for m in &msgs {
                        let who = if m.outgoing {
                            "me".to_string()
                        } else {
                            let st = store.lock().unwrap();
                            let n = st.user_name(m.sender);
                            if n.is_empty() {
                                title.clone()
                            } else {
                                n.to_string()
                            }
                        };
                        let line = if html {
                            export::html_row(m, &who, offset)
                        } else {
                            let mut l = export::json_line(m, &who);
                            l.push('\n');
                            l
                        };
                        w.write_all(line.as_bytes()).map_err(|e| e.to_string())?;
                    }
                    total += msgs.len();
                }
                if html {
                    w.write_all(export::HTML_FOOTER.as_bytes())
                        .map_err(|e| e.to_string())?;
                }
                w.flush().map_err(|e| e.to_string())?;
                Ok(total)
            })();
            let ev = match result {
                Ok(n) => Event::Info {
                    title,
                    body: format!("{n} messages -> {path}"),
                },
                Err(e) => Event::Info {
                    title,
                    body: format!("Export failed: {e}"),
                },
            };
            let _ = events.send(ev);
        });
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
                on_auth(&cfg, &key, &client, &store, &events, &state);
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

fn on_auth(
    cfg: &Config,
    key: &str,
    client: &Arc<Client>,
    store: &Arc<Mutex<Store>>,
    events: &Sender<Event>,
    state: &AuthState,
) {
    match state {
        AuthState::WaitParameters => client.send(cfg.parameters_request(key)),
        AuthState::Ready => {
            let (c, store, events) = (client.clone(), store.clone(), events.clone());
            std::thread::spawn(move || {
                if let Ok(me) = c.call(Json::obj([("@type", "getMe".into())]), CALL_TIMEOUT) {
                    store.lock().unwrap().set_me(&me);
                    let _ = events.send(Event::Chats);
                }
                let _ = c.call(
                    Json::obj([
                        ("@type", "loadActiveStories".into()),
                        ("story_list", Json::obj([("@type", "storyListMain".into())])),
                    ]),
                    CALL_TIMEOUT,
                );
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

/// Dialog title for a translation (the app shows its own localized word).
fn lang_code_title() -> String {
    "Translation".to_string()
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

    #[test]
    fn message_and_chat_actions_send_the_right_requests() {
        let f = Fake::new();
        let (s, _ev) = Session::start(cfg(), f.clone());
        s.send_reply(1, " hi ", 55);
        s.edit_text(1, 9, "fixed");
        s.delete_messages(1, &[9, 10], true);
        s.forward(2, 1, &[9]);
        s.react(1, 9, "👍", true);
        s.react(1, 9, "👍", false);
        s.set_pinned(1, true);
        s.set_muted(1, true);
        s.set_archived(1, true);
        s.mark_unread(1);
        std::thread::sleep(Duration::from_millis(300));
        let all = sent(&f);
        for needle in [
            r#""@type":"inputMessageReplyToMessage""#,
            r#""message_id":55"#,
            r#""@type":"editMessageText""#,
            r#""revoke":true"#,
            r#""@type":"forwardMessages""#,
            r#""from_chat_id":1"#,
            r#""@type":"addMessageReaction""#,
            r#""@type":"removeMessageReaction""#,
            r#""@type":"toggleChatIsPinned""#,
            r#""@type":"setChatNotificationSettings""#,
            r#""mute_for":31622400"#,
            r#""chatListArchive""#,
            r#""@type":"toggleChatIsMarkedAsUnread""#,
        ] {
            assert!(all.contains(needle), "missing {needle} in {all}");
        }
        assert_eq!(all.matches("is_big").count(), 1, "only adding sends is_big");
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn account_actions_send_the_right_requests() {
        let f = Fake::new();
        let (s, _ev) = Session::start(cfg(), f.clone());
        s.vote_poll(1, 9, &[0, 2]);
        s.end_session(77);
        s.end_other_sessions();
        s.clear_cache();
        s.set_privacy(0, Audience::Contacts);
        s.set_privacy(9, Audience::Nobody); // out of range: ignored
        s.set_blocked(5, true);
        s.set_blocked(5, false);
        std::thread::sleep(Duration::from_millis(400));
        let all = sent(&f);
        for needle in [
            r#""@type":"setPollAnswer""#,
            r#""option_ids":[0,2]"#,
            r#""@type":"terminateSession""#,
            r#""session_id":77"#,
            r#""@type":"terminateAllOtherSessions""#,
            r#""@type":"optimizeStorage""#,
            r#""userPrivacySettingShowStatus""#,
            r#""userPrivacySettingRuleAllowContacts""#,
            r#""@type":"setMessageSenderBlockList""#,
            r#""blockListMain""#,
        ] {
            assert!(all.contains(needle), "missing {needle} in {all}");
        }
        assert_eq!(all.matches("setUserPrivacySettingRules").count(), 1);
        assert_eq!(
            all.matches("blockListMain").count(),
            1,
            "unblock sends no list"
        );
        s.with_store(|st| assert_eq!(st.privacy()[0], Audience::Contacts));
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn batch1_requests() {
        let f = Fake::new();
        let (s, _ev) = Session::start(cfg(), f.clone());
        s.send_silent(1, " psst ", 4);
        s.forward_copy(2, 1, &[9]);
        s.load_folder(3);
        s.open_saved(); // not signed in yet: nothing to open
        std::thread::sleep(Duration::from_millis(300));
        let all = sent(&f);
        for needle in [
            r#""disable_notification":true"#,
            r#""message_id":4"#,
            r#""send_copy":true"#,
            r#""chatListFolder""#,
            r#""chat_folder_id":3"#,
        ] {
            assert!(all.contains(needle), "missing {needle} in {all}");
        }
        assert!(!all.contains("createPrivateChat"));
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn batch2_to_5_requests() {
        let f = Fake::new();
        let (s, _ev) = Session::start(cfg(), f.clone());
        s.send_at(1, "later", 1_800_000_000);
        s.set_my_name(" Ada ", "L");
        s.set_my_bio("hi");
        s.set_my_username("@ada");
        s.add_contact("+8801700000000", "Bob", "");
        s.remove_contact(8);
        s.leave_chat(3);
        s.create_group("Team", &[1, 2]);
        s.set_auto_delete(3, 86_400);
        assert!(s.set_proxy("socks5://u:p@h.example:1080"));
        assert!(s.set_proxy("mtproto://m.example:443/ee00"));
        assert!(!s.set_proxy("nonsense"));
        s.disable_proxy();
        s.translate(1, 5, "bn");
        s.invite_link(3);
        s.search_public("rust");
        std::thread::sleep(Duration::from_millis(500));
        let all = sent(&f);
        for needle in [
            r#""@type":"messageSchedulingStateSendAtDate""#,
            r#""send_date":1800000000"#,
            r#""first_name":"Ada""#,
            r#""@type":"setBio""#,
            r#""username":"ada""#,
            r#""@type":"addContact""#,
            r#""@type":"deleteContacts""#,
            r#""@type":"leaveChat""#,
            r#""@type":"createNewBasicGroupChat""#,
            r#""message_auto_delete_time":86400"#,
            r#""@type":"proxyTypeSocks5""#,
            r#""@type":"proxyTypeMtproto""#,
            r#""@type":"disableProxy""#,
            r#""@type":"translateMessageText""#,
            r#""to_language_code":"bn""#,
            r#""@type":"createChatInviteLink""#,
            r#""@type":"searchPublicChats""#,
        ] {
            assert!(all.contains(needle), "missing {needle} in {all}");
        }
        assert_eq!(all.matches(r#""@type":"addProxy""#).count(), 2);
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }

    #[test]
    fn privacy_rules_use_the_first_rule() {
        let rules = |t: &str| Json::parse(&format!(r#"{{"rules":[{{"@type":"{t}"}}]}}"#)).unwrap();
        assert_eq!(
            audience_of(&rules("userPrivacySettingRuleAllowAll")),
            Audience::Everybody
        );
        assert_eq!(
            audience_of(&rules("userPrivacySettingRuleAllowContacts")),
            Audience::Contacts
        );
        assert_eq!(
            audience_of(&rules("userPrivacySettingRuleRestrictAll")),
            Audience::Nobody
        );
        assert_eq!(
            audience_of(&Json::parse(r#"{"rules":[]}"#).unwrap()),
            Audience::Nobody
        );
    }

    #[test]
    fn older_history_does_nothing_without_an_open_chat() {
        let f = Fake::new();
        let (s, _ev) = Session::start(cfg(), f.clone());
        s.load_older(); // nothing open: no request
        std::thread::sleep(Duration::from_millis(80));
        assert!(!sent(&f).contains("getChatHistory"));
        let _ = std::fs::remove_dir_all(cfg().data_dir);
    }
}
