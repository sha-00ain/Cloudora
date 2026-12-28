//! In-memory view model built from TDLib updates. Deliberately small: only
//! the chat list and the messages of the one open chat are kept in RAM.

use crate::json::Json;
use std::collections::{HashMap, HashSet};

/// Messages kept for the open chat; older ones are re-fetched on demand.
pub const MAX_MESSAGES: usize = 200;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum ChatKind {
    Private(i64),
    Basic(i64),
    Super {
        id: i64,
        channel: bool,
    },
    #[default]
    Other,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum MediaKind {
    #[default]
    None,
    Photo,
    Video,
    File,
    Voice,
    Sticker,
}

/// The attachment of a message (if any). `path` is set once downloaded.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Media {
    pub kind: MediaKind,
    pub file_id: i64,
    pub path: String,
    pub name: String,
    pub size: i64,
    pub width: i64,
    pub height: i64,
    /// Sticker emoji.
    pub emoji: String,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Details {
    pub description: String,
    pub username: String,
    pub phone: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Chat {
    pub id: i64,
    pub title: String,
    pub last_text: String,
    pub last_date: i64,
    pub unread: i64,
    /// Position in the main list; 0 = not in the list (archived, left, ...).
    pub order: i64,
    pub pinned: bool,
    pub muted: bool,
    pub kind: ChatKind,
    /// Small profile photo file id (0 = none).
    pub photo_file: i64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Message {
    pub id: i64,
    pub chat_id: i64,
    pub sender: i64,
    pub text: String,
    pub date: i64,
    pub outgoing: bool,
    /// Still being uploaded/sent (local temporary id).
    pub pending: bool,
    pub media: Media,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Change {
    None,
    Chats,
    Messages,
    Both,
}

impl Change {
    fn merge(self, o: Change) -> Change {
        use Change::*;
        match (self, o) {
            (None, x) | (x, None) => x,
            (a, b) if a == b => a,
            _ => Both,
        }
    }
}

#[derive(Default)]
pub struct Store {
    chats: HashMap<i64, Chat>,
    users: HashMap<i64, String>,
    open: Option<i64>,
    messages: Vec<Message>,
    search: Vec<Message>,
    files: HashMap<i64, String>,
    requested: HashSet<i64>,
    open_when_ready: HashSet<i64>,
    ready_to_open: Vec<String>,
    status: HashMap<i64, (bool, i64)>,
    members: HashMap<i64, i64>,
    details: HashMap<i64, Details>,
    pub me: i64,
}

/// One-line preview of any message content.
pub fn summarize(content: &Json) -> String {
    let caption = content.at(&["caption", "text"]).str_or("");
    let with = |tag: &str| {
        if caption.is_empty() {
            tag.to_string()
        } else {
            format!("{tag} {caption}")
        }
    };
    match content.kind() {
        "messageText" => content.at(&["text", "text"]).str_or("").to_string(),
        "messagePhoto" => with("[Photo]"),
        "messageVideo" => with("[Video]"),
        "messageAnimation" => with("[GIF]"),
        "messageAudio" => with("[Audio]"),
        "messageVoiceNote" => with("[Voice message]"),
        "messageVideoNote" => "[Video message]".into(),
        "messageDocument" => {
            let n = content.at(&["document", "file_name"]).str_or("");
            if n.is_empty() {
                with("[File]")
            } else {
                format!("[File] {n}")
            }
        }
        "messageSticker" => format!("{} Sticker", content.at(&["sticker", "emoji"]).str_or(""))
            .trim()
            .to_string(),
        "messageLocation" | "messageVenue" => "[Location]".into(),
        "messageContact" => "[Contact]".into(),
        "messagePoll" => format!(
            "[Poll] {}",
            content.at(&["poll", "question", "text"]).str_or("")
        ),
        "" => String::new(),
        _ => "[Message]".into(),
    }
}

/// Text shown in a bubble: the text itself, or the caption of a media message.
pub fn message_text(content: &Json) -> String {
    match content.kind() {
        "messageText" => content.at(&["text", "text"]).str_or("").to_string(),
        "messageSticker" | "messageVideoNote" => String::new(),
        k if k.starts_with("message") && !content.at(&["caption", "text"]).is_null() => {
            content.at(&["caption", "text"]).str_or("").to_string()
        }
        // Types without media support keep the one-line placeholder.
        "messageLocation" | "messageVenue" | "messageContact" | "messagePoll" => summarize(content),
        "" => String::new(),
        _ => summarize(content),
    }
}

fn file_info(f: &Json) -> (i64, String, i64) {
    let path = if f.at(&["local", "is_downloading_completed"]).as_bool() == Some(true) {
        f.at(&["local", "path"]).str_or("").to_string()
    } else {
        String::new()
    };
    (
        f.get("id").as_i64().unwrap_or(0),
        path,
        f.get("size").as_i64().unwrap_or(0),
    )
}

pub fn parse_media(content: &Json) -> Media {
    let simple = |kind: MediaKind, holder: &str, field: &str| {
        let f = content.at(&[holder, field]);
        let (file_id, path, size) = file_info(f);
        Media {
            kind,
            file_id,
            path,
            size,
            name: content.at(&[holder, "file_name"]).str_or("").to_string(),
            width: content.at(&[holder, "width"]).as_i64().unwrap_or(0),
            height: content.at(&[holder, "height"]).as_i64().unwrap_or(0),
            emoji: String::new(),
        }
    };
    match content.kind() {
        "messagePhoto" => {
            // Largest size up to 1000 px wide keeps memory and traffic small.
            let sizes = content.at(&["photo", "sizes"]).as_array();
            let pick = sizes
                .iter()
                .filter(|s| s.get("width").as_i64().unwrap_or(0) <= 1000)
                .max_by_key(|s| s.get("width").as_i64().unwrap_or(0))
                .or_else(|| {
                    sizes
                        .iter()
                        .min_by_key(|s| s.get("width").as_i64().unwrap_or(i64::MAX))
                });
            match pick {
                Some(p) => {
                    let (file_id, path, size) = file_info(p.get("photo"));
                    Media {
                        kind: MediaKind::Photo,
                        file_id,
                        path,
                        size,
                        width: p.get("width").as_i64().unwrap_or(0),
                        height: p.get("height").as_i64().unwrap_or(0),
                        ..Media::default()
                    }
                }
                None => Media::default(),
            }
        }
        "messageVideo" => simple(MediaKind::Video, "video", "video"),
        "messageAnimation" => simple(MediaKind::Video, "animation", "animation"),
        "messageDocument" => simple(MediaKind::File, "document", "document"),
        "messageAudio" => simple(MediaKind::File, "audio", "audio"),
        "messageVoiceNote" => simple(MediaKind::Voice, "voice_note", "voice"),
        "messageSticker" => Media {
            kind: MediaKind::Sticker,
            emoji: content.at(&["sticker", "emoji"]).str_or("").to_string(),
            ..Media::default()
        },
        _ => Media::default(),
    }
}

pub fn parse_chat_kind(t: &Json) -> ChatKind {
    match t.kind() {
        "chatTypePrivate" => ChatKind::Private(t.get("user_id").as_i64().unwrap_or(0)),
        "chatTypeBasicGroup" => ChatKind::Basic(t.get("basic_group_id").as_i64().unwrap_or(0)),
        "chatTypeSupergroup" => ChatKind::Super {
            id: t.get("supergroup_id").as_i64().unwrap_or(0),
            channel: t.get("is_channel").as_bool().unwrap_or(false),
        },
        _ => ChatKind::Other,
    }
}

pub fn parse_message(m: &Json) -> Message {
    let sender = match m.at(&["sender_id", "@type"]).str_or("") {
        "messageSenderUser" => m.at(&["sender_id", "user_id"]).as_i64().unwrap_or(0),
        _ => m.at(&["sender_id", "chat_id"]).as_i64().unwrap_or(0),
    };
    // Local messages still being sent carry a "sending_state".
    let pending = !m.get("sending_state").is_null();
    Message {
        id: m.get("id").as_i64().unwrap_or(0),
        chat_id: m.get("chat_id").as_i64().unwrap_or(0),
        sender,
        text: message_text(m.get("content")),
        media: parse_media(m.get("content")),
        date: m.get("date").as_i64().unwrap_or(0),
        outgoing: m.get("is_outgoing").as_bool().unwrap_or(false),
        pending,
    }
}

fn main_list_position(positions: &Json) -> Option<(i64, bool)> {
    positions
        .as_array()
        .iter()
        .find(|p| p.at(&["list", "@type"]).str_or("") == "chatListMain")
        .map(|p| {
            (
                p.get("order").as_i64().unwrap_or(0),
                p.get("is_pinned").as_bool().unwrap_or(false),
            )
        })
}

impl Store {
    pub fn new() -> Store {
        Store::default()
    }

    pub fn user_name(&self, id: i64) -> &str {
        self.users.get(&id).map(String::as_str).unwrap_or("")
    }

    pub fn open_chat(&self) -> Option<i64> {
        self.open
    }

    pub fn chat(&self, id: i64) -> Option<&Chat> {
        self.chats.get(&id)
    }

    /// Main-list chats, pinned first, newest first.
    pub fn chat_list(&self) -> Vec<&Chat> {
        let mut v: Vec<&Chat> = self.chats.values().filter(|c| c.order > 0).collect();
        v.sort_by(|a, b| b.order.cmp(&a.order).then(a.id.cmp(&b.id)));
        v
    }

    pub fn messages(&self) -> &[Message] {
        &self.messages
    }

    /// Switches the open chat and clears the previous chat's messages.
    /// Local path of an attachment (empty until downloaded).
    pub fn media_path(&self, m: &Media) -> String {
        self.files
            .get(&m.file_id)
            .cloned()
            .unwrap_or_else(|| m.path.clone())
    }

    pub fn avatar_path(&self, c: &Chat) -> String {
        self.files.get(&c.photo_file).cloned().unwrap_or_default()
    }

    /// File ids worth downloading now: photos in the open chat and chat
    /// avatars in the list. Each id is returned once.
    pub fn pending_downloads(&mut self) -> Vec<i64> {
        let mut want: Vec<i64> = self
            .messages
            .iter()
            .filter(|m| m.media.kind == MediaKind::Photo && m.media.file_id != 0)
            .map(|m| m.media.file_id)
            .collect();
        let mut order: Vec<&Chat> = self
            .chats
            .values()
            .filter(|c| c.order > 0 && c.photo_file != 0)
            .collect();
        order.sort_by_key(|c| std::cmp::Reverse(c.order));
        want.extend(order.iter().take(60).map(|c| c.photo_file));
        want.retain(|id| !self.files.contains_key(id) && self.requested.insert(*id));
        want
    }

    /// The user asked to open a file: returns its path if present, else
    /// remembers to open it when the download completes (returns `None`).
    pub fn request_open(&mut self, file_id: i64) -> Option<String> {
        if let Some(p) = self.files.get(&file_id) {
            return Some(p.clone());
        }
        self.open_when_ready.insert(file_id);
        self.requested.insert(file_id);
        None
    }

    pub fn take_ready_opens(&mut self) -> Vec<String> {
        std::mem::take(&mut self.ready_to_open)
    }

    /// (online, last-seen unix time) of a user, when known.
    pub fn user_status(&self, id: i64) -> Option<(bool, i64)> {
        self.status.get(&id).copied()
    }

    pub fn member_count(&self, chat_id: i64) -> Option<i64> {
        self.members.get(&chat_id).copied()
    }

    pub fn set_member_count(&mut self, chat_id: i64, n: i64) {
        self.members.insert(chat_id, n);
    }

    pub fn details(&self, chat_id: i64) -> Option<&Details> {
        self.details.get(&chat_id)
    }

    pub fn set_details(&mut self, chat_id: i64, d: Details) {
        self.details.insert(chat_id, d);
    }

    /// Chats whose title contains `query` (case-insensitive), in list order.
    pub fn search_chats(&self, query: &str) -> Vec<&Chat> {
        let q = query.trim().to_lowercase();
        self.chat_list()
            .into_iter()
            .filter(|c| q.is_empty() || c.title.to_lowercase().contains(&q))
            .collect()
    }

    pub fn search_results(&self) -> &[Message] {
        &self.search
    }

    pub fn clear_search(&mut self) {
        self.search.clear();
    }

    /// `searchChatMessages` reply (newest first) for the open chat.
    pub fn set_search_reply(&mut self, chat_id: i64, reply: &Json) {
        if self.open != Some(chat_id) {
            return;
        }
        self.search = reply
            .get("messages")
            .as_array()
            .iter()
            .filter(|m| !m.is_null())
            .map(parse_message)
            .collect();
        self.search.reverse();
    }

    /// (title, body) for a desktop notification, if this update deserves one:
    /// an incoming message in a chat that is not open and not muted.
    pub fn notice_for(&self, u: &Json) -> Option<(String, String)> {
        if u.kind() != "updateNewMessage" {
            return None;
        }
        let m = parse_message(u.get("message"));
        if m.outgoing || m.id <= 0 || Some(m.chat_id) == self.open {
            return None;
        }
        let chat = self.chats.get(&m.chat_id)?;
        if chat.muted || chat.order == 0 {
            return None;
        }
        let what = if !m.text.is_empty() {
            m.text.clone()
        } else {
            summarize(u.at(&["message", "content"]))
        };
        let body = match chat.kind {
            ChatKind::Private(_) => what,
            _ => match self.user_name(m.sender) {
                "" => what,
                n => format!("{n}: {what}"),
            },
        };
        Some((chat.title.clone(), body))
    }

    pub fn set_open(&mut self, chat: Option<i64>) {
        if self.open != chat {
            self.open = chat;
            self.messages.clear();
            self.search.clear();
        }
    }

    /// `getChatHistory` reply: `messages` arrive newest first.
    pub fn set_history(&mut self, chat_id: i64, reply: &Json) -> Change {
        if self.open != Some(chat_id) {
            return Change::None;
        }
        for m in reply.get("messages").as_array() {
            if !m.is_null() {
                self.insert(parse_message(m));
            }
        }
        Change::Messages
    }

    fn insert(&mut self, msg: Message) {
        if msg.chat_id != self.open.unwrap_or(i64::MIN) {
            return;
        }
        if msg.media.file_id != 0 && !msg.media.path.is_empty() {
            self.files.insert(msg.media.file_id, msg.media.path.clone());
        }
        match self.messages.binary_search_by(|x| x.id.cmp(&msg.id)) {
            Ok(i) => self.messages[i] = msg,
            Err(i) => self.messages.insert(i, msg),
        }
        if self.messages.len() > MAX_MESSAGES {
            let drop = self.messages.len() - MAX_MESSAGES;
            self.messages.drain(..drop);
        }
    }

    fn upsert_chat(&mut self, c: &Json) {
        let id = c.get("id").as_i64().unwrap_or(0);
        if id == 0 {
            return;
        }
        let (order, pinned) = main_list_position(c.get("positions")).unwrap_or((0, false));
        let last = c.get("last_message");
        let chat = Chat {
            id,
            title: c.get("title").str_or("").to_string(),
            last_text: summarize(last.get("content")),
            last_date: last.get("date").as_i64().unwrap_or(0),
            unread: c.get("unread_count").as_i64().unwrap_or(0),
            order,
            pinned,
            muted: c
                .at(&["notification_settings", "mute_for"])
                .as_i64()
                .unwrap_or(0)
                > 0,
            kind: parse_chat_kind(c.get("type")),
            photo_file: {
                let (fid, path, _) = file_info(c.at(&["photo", "small"]));
                if !path.is_empty() {
                    self.files.insert(fid, path);
                }
                fid
            },
        };
        self.chats.insert(id, chat);
    }

    pub fn apply(&mut self, u: &Json) -> Change {
        let chat_id = u.get("chat_id").as_i64().unwrap_or(0);
        match u.kind() {
            "updateNewChat" => {
                self.upsert_chat(u.get("chat"));
                Change::Chats
            }
            "updateChatTitle" => {
                self.with_chat(chat_id, |c| c.title = u.get("title").str_or("").to_string())
            }
            "updateChatLastMessage" => {
                let last = u.get("last_message");
                let pos = u.get("positions");
                self.with_chat(chat_id, |c| {
                    c.last_text = summarize(last.get("content"));
                    c.last_date = last.get("date").as_i64().unwrap_or(0);
                    if let Some((o, p)) = main_list_position(pos) {
                        c.order = o;
                        c.pinned = p;
                    } else {
                        c.order = 0;
                    }
                })
            }
            "updateChatPosition" => {
                let p = u.get("position");
                if p.at(&["list", "@type"]).str_or("") != "chatListMain" {
                    return Change::None;
                }
                let (o, pin) = (
                    p.get("order").as_i64().unwrap_or(0),
                    p.get("is_pinned").as_bool().unwrap_or(false),
                );
                self.with_chat(chat_id, |c| {
                    c.order = o;
                    c.pinned = pin;
                })
            }
            "updateChatReadInbox" => {
                let n = u.get("unread_count").as_i64().unwrap_or(0);
                self.with_chat(chat_id, |c| c.unread = n)
            }
            "updateChatNotificationSettings" => {
                let m = u
                    .at(&["notification_settings", "mute_for"])
                    .as_i64()
                    .unwrap_or(0)
                    > 0;
                self.with_chat(chat_id, |c| c.muted = m)
            }
            "updateFile" => {
                let f = u.get("file");
                let (id, path, _) = file_info(f);
                if path.is_empty() {
                    return Change::None;
                }
                self.files.insert(id, path.clone());
                if self.open_when_ready.remove(&id) {
                    self.ready_to_open.push(path);
                }
                Change::Both
            }
            "updateUserStatus" => {
                let st = u.get("status");
                let online = st.kind() == "userStatusOnline";
                let was = st.get("was_online").as_i64().unwrap_or(0);
                self.status
                    .insert(u.get("user_id").as_i64().unwrap_or(0), (online, was));
                Change::Messages
            }
            "updateUser" => {
                let us = u.get("user");
                let name = format!(
                    "{} {}",
                    us.get("first_name").str_or(""),
                    us.get("last_name").str_or("")
                );
                let uid = us.get("id").as_i64().unwrap_or(0);
                self.users.insert(uid, name.trim().to_string());
                if !us.get("status").is_null() {
                    let st = us.get("status");
                    let was = st.get("was_online").as_i64().unwrap_or(0);
                    self.status
                        .insert(uid, (st.kind() == "userStatusOnline", was));
                }
                Change::None
            }
            "updateNewMessage" => {
                let before = self.messages.len();
                self.insert(parse_message(u.get("message")));
                if self.messages.len() != before || self.open.is_some() {
                    Change::Messages
                } else {
                    Change::None
                }
            }
            "updateMessageSendSucceeded" => {
                let old = u.get("old_message_id").as_i64().unwrap_or(0);
                self.messages.retain(|m| !(m.id == old));
                self.insert(parse_message(u.get("message")));
                Change::Messages
            }
            "updateMessageContent" => {
                let id = u.get("message_id").as_i64().unwrap_or(0);
                let text = message_text(u.get("new_content"));
                let media = parse_media(u.get("new_content"));
                match self
                    .messages
                    .iter_mut()
                    .find(|m| m.id == id && m.chat_id == chat_id)
                {
                    Some(m) => {
                        m.text = text;
                        m.media = media;
                        Change::Messages
                    }
                    None => Change::None,
                }
            }
            "updateDeleteMessages" => {
                if u.get("is_permanent").as_bool() != Some(true) {
                    return Change::None;
                }
                let ids: Vec<i64> = u
                    .get("message_ids")
                    .as_array()
                    .iter()
                    .filter_map(Json::as_i64)
                    .collect();
                let before = self.messages.len();
                self.messages
                    .retain(|m| !(m.chat_id == chat_id && ids.contains(&m.id)));
                if before != self.messages.len() {
                    Change::Messages
                } else {
                    Change::None
                }
            }
            _ => Change::None,
        }
    }

    fn with_chat(&mut self, id: i64, f: impl FnOnce(&mut Chat)) -> Change {
        match self.chats.get_mut(&id) {
            Some(c) => {
                f(c);
                Change::Chats
            }
            None => Change::None,
        }
    }

    /// Applies a batch and reports what the UI must redraw.
    pub fn apply_all<'a>(&mut self, updates: impl IntoIterator<Item = &'a Json>) -> Change {
        updates
            .into_iter()
            .fold(Change::None, |acc, u| acc.merge(self.apply(u)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn j(s: &str) -> Json {
        Json::parse(s).unwrap()
    }

    fn new_chat(id: i64, title: &str, order: i64) -> Json {
        j(&format!(
            r#"{{"@type":"updateNewChat","chat":{{"id":{id},"title":"{title}","unread_count":2,
            "positions":[{{"list":{{"@type":"chatListMain"}},"order":"{order}","is_pinned":false}}],
            "last_message":{{"date":100,"content":{{"@type":"messageText","text":{{"text":"hi"}}}}}}}}}}"#
        ))
    }

    #[test]
    fn chat_list_sorted_by_order_and_filters_unlisted() {
        let mut s = Store::new();
        s.apply(&new_chat(1, "A", 10));
        s.apply(&new_chat(2, "B", 30));
        s.apply(&new_chat(3, "C", 0));
        let ids: Vec<i64> = s.chat_list().iter().map(|c| c.id).collect();
        assert_eq!(ids, vec![2, 1]);
        assert_eq!(s.chat(1).unwrap().last_text, "hi");
        assert_eq!(s.chat(1).unwrap().unread, 2);
    }

    #[test]
    fn position_and_read_updates() {
        let mut s = Store::new();
        s.apply(&new_chat(1, "A", 10));
        s.apply(&j(r#"{"@type":"updateChatPosition","chat_id":1,"position":{"list":{"@type":"chatListMain"},"order":"99","is_pinned":true}}"#));
        s.apply(&j(
            r#"{"@type":"updateChatReadInbox","chat_id":1,"unread_count":0}"#,
        ));
        let c = s.chat(1).unwrap();
        assert_eq!((c.order, c.pinned, c.unread), (99, true, 0));
        // positions in other lists (archive) are ignored
        let ch = s.apply(&j(r#"{"@type":"updateChatPosition","chat_id":1,"position":{"list":{"@type":"chatListArchive"},"order":"1"}}"#));
        assert_eq!(ch, Change::None);
        assert_eq!(s.chat(1).unwrap().order, 99);
    }

    fn msg(id: i64, chat: i64, text: &str) -> String {
        format!(
            r#"{{"id":{id},"chat_id":{chat},"date":{id},"is_outgoing":false,"sender_id":{{"@type":"messageSenderUser","user_id":5}},
            "content":{{"@type":"messageText","text":{{"text":"{text}"}}}}}}"#
        )
    }

    #[test]
    fn history_is_sorted_deduped_and_capped() {
        let mut s = Store::new();
        s.set_open(Some(1));
        let list: Vec<String> = (1..=250).rev().map(|i| msg(i, 1, "x")).collect();
        let reply = j(&format!(r#"{{"messages":[{}]}}"#, list.join(",")));
        assert_eq!(s.set_history(1, &reply), Change::Messages);
        s.set_history(1, &reply); // duplicate load changes nothing
        assert_eq!(s.messages().len(), MAX_MESSAGES);
        assert_eq!(s.messages().first().unwrap().id, 51);
        assert_eq!(s.messages().last().unwrap().id, 250);
    }

    #[test]
    fn messages_of_other_chats_are_ignored() {
        let mut s = Store::new();
        s.set_open(Some(1));
        s.apply(&j(&format!(
            r#"{{"@type":"updateNewMessage","message":{}}}"#,
            msg(5, 2, "other")
        )));
        assert!(s.messages().is_empty());
        s.apply(&j(&format!(
            r#"{{"@type":"updateNewMessage","message":{}}}"#,
            msg(6, 1, "mine")
        )));
        assert_eq!(s.messages().len(), 1);
        s.set_open(Some(2));
        assert!(s.messages().is_empty());
    }

    #[test]
    fn send_succeeded_replaces_local_message() {
        let mut s = Store::new();
        s.set_open(Some(1));
        let local = msg(-1, 1, "hey").replace(
            r#""is_outgoing":false"#,
            r#""is_outgoing":true,"sending_state":{"@type":"messageSendingStatePending"}"#,
        );
        s.apply(&j(&format!(
            r#"{{"@type":"updateNewMessage","message":{local}}}"#
        )));
        assert!(s.messages()[0].pending);
        s.apply(&j(&format!(
            r#"{{"@type":"updateMessageSendSucceeded","old_message_id":-1,"message":{}}}"#,
            msg(900, 1, "hey")
        )));
        assert_eq!(s.messages().len(), 1);
        assert_eq!(s.messages()[0].id, 900);
        assert!(!s.messages()[0].pending);
    }

    #[test]
    fn delete_edit_and_user_names() {
        let mut s = Store::new();
        s.set_open(Some(1));
        s.apply(&j(&format!(
            r#"{{"@type":"updateNewMessage","message":{}}}"#,
            msg(7, 1, "a")
        )));
        s.apply(&j(r#"{"@type":"updateMessageContent","chat_id":1,"message_id":7,"new_content":{"@type":"messageText","text":{"text":"b"}}}"#));
        assert_eq!(s.messages()[0].text, "b");
        s.apply(&j(r#"{"@type":"updateDeleteMessages","chat_id":1,"message_ids":[7],"is_permanent":false}"#));
        assert_eq!(
            s.messages().len(),
            1,
            "from_cache/non-permanent deletes are ignored"
        );
        s.apply(&j(
            r#"{"@type":"updateDeleteMessages","chat_id":1,"message_ids":[7],"is_permanent":true}"#,
        ));
        assert!(s.messages().is_empty());
        s.apply(&j(
            r#"{"@type":"updateUser","user":{"id":5,"first_name":"Ada","last_name":"L"}}"#,
        ));
        assert_eq!(s.user_name(5), "Ada L");
    }

    #[test]
    fn summaries() {
        let d = j(r#"{"@type":"messageDocument","document":{"file_name":"a.pdf"}}"#);
        assert_eq!(summarize(&d), "[File] a.pdf");
        let p = j(r#"{"@type":"messagePhoto","caption":{"text":"sunset"}}"#);
        assert_eq!(summarize(&p), "[Photo] sunset");
        assert_eq!(
            summarize(&j(r#"{"@type":"messageSticker","sticker":{"emoji":"😀"}}"#)),
            "😀 Sticker"
        );
    }

    fn photo_msg(id: i64, chat: i64) -> String {
        format!(
            r#"{{"id":{id},"chat_id":{chat},"date":5,"is_outgoing":false,"sender_id":{{"@type":"messageSenderUser","user_id":5}},
            "content":{{"@type":"messagePhoto","caption":{{"text":"cap"}},"photo":{{"sizes":[
              {{"width":90,"height":60,"photo":{{"id":11,"size":1,"local":{{}}}}}},
              {{"width":800,"height":533,"photo":{{"id":12,"size":9,"local":{{}}}}}},
              {{"width":2560,"height":1700,"photo":{{"id":13,"size":99,"local":{{}}}}}}]}}}}}}"#
        )
    }

    #[test]
    fn photo_picks_reasonable_size_and_downloads_once() {
        let mut s = Store::new();
        s.set_open(Some(1));
        s.apply(&j(&format!(
            r#"{{"@type":"updateNewMessage","message":{}}}"#,
            photo_msg(9, 1)
        )));
        let m = &s.messages()[0];
        assert_eq!(
            (m.media.kind, m.media.file_id, m.media.width),
            (MediaKind::Photo, 12, 800)
        );
        assert_eq!(m.text, "cap");
        assert_eq!(s.pending_downloads(), vec![12]);
        assert!(s.pending_downloads().is_empty(), "each id only once");
        assert_eq!(s.media_path(&s.messages()[0].media.clone()), "");
        let ch = s.apply(&j(r#"{"@type":"updateFile","file":{"id":12,"local":{"path":"C:/x.jpg","is_downloading_completed":true}}}"#));
        assert_eq!(ch, Change::Both);
        assert_eq!(s.media_path(&s.messages()[0].media.clone()), "C:/x.jpg");
    }

    #[test]
    fn open_file_waits_for_download() {
        let mut s = Store::new();
        assert_eq!(s.request_open(5), None);
        s.apply(&j(r#"{"@type":"updateFile","file":{"id":5,"local":{"path":"/tmp/a.pdf","is_downloading_completed":true}}}"#));
        assert_eq!(s.take_ready_opens(), vec!["/tmp/a.pdf".to_string()]);
        assert!(s.take_ready_opens().is_empty());
        assert_eq!(s.request_open(5), Some("/tmp/a.pdf".into()));
    }

    #[test]
    fn notifications_only_for_unmuted_incoming_in_other_chats() {
        let mut s = Store::new();
        s.apply(&new_chat(1, "Ada", 10));
        s.apply(&new_chat(2, "Muted", 20));
        s.apply(&j(r#"{"@type":"updateChatNotificationSettings","chat_id":2,"notification_settings":{"mute_for":9999}}"#));
        let upd = |chat, id| {
            j(&format!(
                r#"{{"@type":"updateNewMessage","message":{}}}"#,
                msg(id, chat, "yo")
            ))
        };
        assert_eq!(s.notice_for(&upd(1, 5)), Some(("Ada".into(), "yo".into())));
        assert_eq!(s.notice_for(&upd(2, 5)), None, "muted");
        s.set_open(Some(1));
        assert_eq!(s.notice_for(&upd(1, 6)), None, "chat is open");
    }

    #[test]
    fn chat_search_is_case_insensitive() {
        let mut s = Store::new();
        s.apply(&new_chat(1, "Ada Lovelace", 10));
        s.apply(&new_chat(2, "Bob", 20));
        assert_eq!(s.search_chats("ADA").len(), 1);
        assert_eq!(s.search_chats("").len(), 2);
        assert!(s.search_chats("zzz").is_empty());
    }

    #[test]
    fn in_chat_search_results_are_oldest_first() {
        let mut s = Store::new();
        s.set_open(Some(1));
        let r = j(&format!(
            r#"{{"messages":[{},{}]}}"#,
            msg(8, 1, "b"),
            msg(3, 1, "a")
        ));
        s.set_search_reply(1, &r);
        let ids: Vec<i64> = s.search_results().iter().map(|m| m.id).collect();
        assert_eq!(ids, vec![3, 8]);
        s.set_open(Some(2));
        assert!(s.search_results().is_empty());
    }

    #[test]
    fn chat_kind_and_status() {
        let mut s = Store::new();
        s.apply(&j(r#"{"@type":"updateNewChat","chat":{"id":-100,"title":"G","type":{"@type":"chatTypeSupergroup","supergroup_id":77,"is_channel":true},
            "positions":[{"list":{"@type":"chatListMain"},"order":"5"}]}}"#));
        assert_eq!(
            s.chat(-100).unwrap().kind,
            ChatKind::Super {
                id: 77,
                channel: true
            }
        );
        s.apply(&j(r#"{"@type":"updateUserStatus","user_id":5,"status":{"@type":"userStatusOffline","was_online":1234}}"#));
        assert_eq!(s.user_status(5), Some((false, 1234)));
    }
}
