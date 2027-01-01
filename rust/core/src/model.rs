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
    /// Animated / video sticker (not drawn; the emoji is shown instead).
    pub animated: bool,
    /// Which system decoder an animated item needs.
    pub anim: Anim,
}

/// Animation container. TGS (Lottie) has no operating-system decoder, so it stays an emoji.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Anim {
    #[default]
    None,
    Gif,
    Mp4,
    Webm,
    Tgs,
}

impl Anim {
    /// Frames can be drawn: GIF/animated WebP by the image decoder, MP4/WebM by Media Foundation.
    pub fn playable(self, video_decoder: bool) -> bool {
        match self {
            Anim::Gif => true,
            Anim::Mp4 | Anim::Webm => video_decoder,
            Anim::None | Anim::Tgs => false,
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct PollOption {
    pub text: String,
    pub votes: i64,
    pub percent: i64,
    pub chosen: bool,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Poll {
    pub id: i64,
    pub question: String,
    pub options: Vec<PollOption>,
    pub total_voters: i64,
    pub closed: bool,
    pub anonymous: bool,
    pub multiple: bool,
}

/// TDLib connection state, for the "Connecting…" banner.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Connection {
    #[default]
    Ready,
    Connecting,
    Updating,
    WaitingForNetwork,
}

/// Who may see something (privacy settings).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Audience {
    #[default]
    Everybody,
    Contacts,
    Nobody,
}

/// One logged-in device.
#[derive(Debug, Clone, PartialEq)]
pub struct ActiveSession {
    pub id: i64,
    pub device: String,
    pub app: String,
    pub location: String,
    pub last_active: i64,
    pub current: bool,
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
    /// Position in the archive list; 0 = not archived.
    pub archive_order: i64,
    /// (folder id, order) for every chat folder the chat belongs to.
    pub folders: Vec<(i64, i64)>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Reaction {
    pub emoji: String,
    pub count: i64,
    pub mine: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum EntityKind {
    Bold,
    Italic,
    Underline,
    Strike,
    Code,
    Pre,
    Url,
    TextUrl,
    Mention,
    Hashtag,
    Spoiler,
    #[default]
    Other,
}

/// Formatting span; `offset`/`length` are UTF-16 units, as sent by Telegram.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Entity {
    pub kind: EntityKind,
    pub offset: usize,
    pub length: usize,
    pub url: String,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct LinkPreview {
    pub title: String,
    pub site: String,
    pub description: String,
    pub url: String,
}

#[derive(Debug, Clone, PartialEq, Default)]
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
    /// Id of the message this one replies to (0 = none).
    pub reply_to: i64,
    pub edited: bool,
    pub forwarded: bool,
    pub can_edit: bool,
    pub can_delete_all: bool,
    pub reactions: Vec<Reaction>,
    pub poll: Option<Poll>,
    /// View counter of channel posts (0 = not shown).
    pub views: i64,
    pub entities: Vec<Entity>,
    pub link: Option<LinkPreview>,
    /// Deleted on the server but kept here because "keep deleted messages" is on (this session only).
    pub deleted: bool,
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

/// A chat (or person) that currently has stories.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StoryChat {
    pub chat_id: i64,
    pub order: i64,
    pub max_read: i64,
    pub ids: Vec<i64>,
}

impl StoryChat {
    /// First story the user has not seen (or the first one when all are seen).
    pub fn next_id(&self) -> Option<i64> {
        self.ids
            .iter()
            .copied()
            .find(|id| *id > self.max_read)
            .or_else(|| self.ids.first().copied())
    }

    pub fn unread(&self) -> bool {
        self.ids.iter().any(|id| *id > self.max_read)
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
    contacts: Vec<(i64, String)>,
    me_name: String,
    me_details: Details,
    pub me: i64,
    connection: Connection,
    sessions: Vec<ActiveSession>,
    /// (files size, database size) in bytes.
    storage: (i64, i64),
    /// Last seen, profile photo, calls, forwards.
    privacy: [Audience; 4],
    blocked: Vec<(i64, String)>,
    /// Chat folders (id, name) in the user's order.
    folders: Vec<(i64, String)>,
    keep_deleted: bool,
    /// false = photos wait until tapped (data saver).
    no_auto_photos: bool,
    /// Chats with active stories, newest first.
    stories: Vec<StoryChat>,
    /// The UI can decode MP4/WebM (Media Foundation / Android MediaCodec).
    video_decoder: bool,
    /// Pinned message of the open chat: (id, one-line text).
    pinned_message: Option<(i64, String)>,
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
        "messageLocation" | "messageVenue" => location_text(content),
        "messageContact" => "[Contact]".into(),
        "messagePoll" => format!(
            "[Poll] {}",
            content.at(&["poll", "question", "text"]).str_or("")
        ),
        "" => String::new(),
        _ => "[Message]".into(),
    }
}

/// "📍 lat, lon" plus a map link (`messageLocation` or `messageVenue`).
fn location_text(content: &Json) -> String {
    let loc = if content.kind() == "messageVenue" {
        content.at(&["venue", "location"])
    } else {
        content.at(&["location"])
    };
    let lat = loc.at(&["latitude"]).as_f64().unwrap_or(f64::NAN);
    let lon = loc.at(&["longitude"]).as_f64().unwrap_or(f64::NAN);
    if lat.is_nan() || lon.is_nan() {
        return "[Location]".into();
    }
    format!("📍 {lat:.5}, {lon:.5}\nhttps://www.openstreetmap.org/?mlat={lat:.5}&mlon={lon:.5}#map=16/{lat:.5}/{lon:.5}")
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
        "messagePoll" => String::new(),
        "messageLocation" | "messageVenue" | "messageContact" => summarize(content),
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
            animated: false,
            anim: Anim::None,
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
        "messageAnimation" => {
            let mut m = simple(MediaKind::Video, "animation", "animation");
            let gif = content.at(&["animation", "mime_type"]).str_or("") == "image/gif";
            m.anim = if gif { Anim::Gif } else { Anim::Mp4 };
            m.animated = true;
            m
        }
        "messageDocument" => simple(MediaKind::File, "document", "document"),
        "messageAudio" => simple(MediaKind::File, "audio", "audio"),
        "messageVoiceNote" => simple(MediaKind::Voice, "voice_note", "voice"),
        "messageSticker" => {
            let st = content.get("sticker");
            let (file_id, path, size) = file_info(st.get("sticker"));
            let anim = match st.at(&["format", "@type"]).str_or("") {
                "stickerFormatTgs" => Anim::Tgs,
                "stickerFormatWebm" => Anim::Webm,
                _ => Anim::None,
            };
            let animated = anim != Anim::None;
            Media {
                kind: MediaKind::Sticker,
                file_id,
                path,
                size,
                width: st.get("width").as_i64().unwrap_or(0),
                height: st.get("height").as_i64().unwrap_or(0),
                emoji: st.get("emoji").str_or("").to_string(),
                animated,
                anim,
                ..Media::default()
            }
        }
        _ => Media::default(),
    }
}

pub fn parse_chat_kind(t: &Json) -> ChatKind {
    match t.kind() {
        // Secret chats are handled by TDLib (encryption included); the UI treats them like private chats.
        "chatTypePrivate" | "chatTypeSecret" => {
            ChatKind::Private(t.get("user_id").as_i64().unwrap_or(0))
        }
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
        reply_to: if m.at(&["reply_to", "@type"]).str_or("") == "messageReplyToMessage" {
            m.at(&["reply_to", "message_id"]).as_i64().unwrap_or(0)
        } else {
            0
        },
        edited: m.get("edit_date").as_i64().unwrap_or(0) > 0,
        forwarded: !m.get("forward_info").is_null(),
        can_edit: m.get("can_be_edited").as_bool().unwrap_or(false),
        can_delete_all: m
            .get("can_be_deleted_for_all_users")
            .as_bool()
            .unwrap_or(false),
        reactions: parse_reactions(m.at(&["interaction_info", "reactions"])),
        poll: parse_poll(m.get("content")),
        views: m
            .at(&["interaction_info", "view_count"])
            .as_i64()
            .unwrap_or(0),
        entities: parse_entities(m.get("content")),
        link: parse_link_preview(m.get("content")),
        deleted: false,
    }
}

fn parse_entities(content: &Json) -> Vec<Entity> {
    let formatted = if content.kind() == "messageText" {
        content.get("text")
    } else {
        content.get("caption")
    };
    formatted
        .get("entities")
        .as_array()
        .iter()
        .map(|e| {
            let t = e.get("type");
            let kind = match t.kind() {
                "textEntityTypeBold" => EntityKind::Bold,
                "textEntityTypeItalic" => EntityKind::Italic,
                "textEntityTypeUnderline" => EntityKind::Underline,
                "textEntityTypeStrikethrough" => EntityKind::Strike,
                "textEntityTypeCode" => EntityKind::Code,
                "textEntityTypePre" | "textEntityTypePreCode" => EntityKind::Pre,
                "textEntityTypeUrl" => EntityKind::Url,
                "textEntityTypeTextUrl" => EntityKind::TextUrl,
                "textEntityTypeMention" | "textEntityTypeMentionName" => EntityKind::Mention,
                "textEntityTypeHashtag" => EntityKind::Hashtag,
                "textEntityTypeSpoiler" => EntityKind::Spoiler,
                _ => EntityKind::Other,
            };
            Entity {
                kind,
                offset: e.get("offset").as_i64().unwrap_or(0).max(0) as usize,
                length: e.get("length").as_i64().unwrap_or(0).max(0) as usize,
                url: t.get("url").str_or("").to_string(),
            }
        })
        .collect()
}

/// Web page preview of a text message (`link_preview` in TDLib 1.8.6x, `web_page` before).
fn parse_link_preview(content: &Json) -> Option<LinkPreview> {
    if content.kind() != "messageText" {
        return None;
    }
    let p = if content.get("link_preview").is_null() {
        content.get("web_page")
    } else {
        content.get("link_preview")
    };
    if p.is_null() {
        return None;
    }
    let desc = p.get("description");
    let description = desc
        .get("text")
        .as_str()
        .or(desc.as_str())
        .unwrap_or("")
        .to_string();
    let lp = LinkPreview {
        title: p.get("title").str_or("").to_string(),
        site: p.get("site_name").str_or("").to_string(),
        description,
        url: p.get("url").str_or("").to_string(),
    };
    (!lp.title.is_empty() || !lp.description.is_empty()).then_some(lp)
}

/// `messagePoll` content -> poll (None for other content).
pub fn parse_poll(content: &Json) -> Option<Poll> {
    if content.kind() != "messagePoll" {
        return None;
    }
    Some(parse_poll_body(content.get("poll")))
}

/// Question/option texts are `formattedText` in recent TDLib, plain strings in older ones.
fn rich_text(v: &Json) -> String {
    match v.as_str() {
        Some(s) => s.to_string(),
        None => v.get("text").str_or("").to_string(),
    }
}

pub fn parse_poll_body(p: &Json) -> Poll {
    Poll {
        id: p.get("id").as_i64().unwrap_or(0),
        question: rich_text(p.get("question")),
        options: p
            .get("options")
            .as_array()
            .iter()
            .map(|o| PollOption {
                text: rich_text(o.get("text")),
                votes: o.get("voter_count").as_i64().unwrap_or(0),
                percent: o.get("vote_percentage").as_i64().unwrap_or(0),
                chosen: o.get("is_chosen").as_bool().unwrap_or(false),
            })
            .collect(),
        total_voters: p.get("total_voter_count").as_i64().unwrap_or(0),
        closed: p.get("is_closed").as_bool().unwrap_or(false),
        anonymous: p.get("is_anonymous").as_bool().unwrap_or(true),
        multiple: p
            .at(&["type", "allow_multiple_answers"])
            .as_bool()
            .unwrap_or(false),
    }
}

/// `messageReactions` (or its `reactions` array) -> chips. Custom emoji reactions are skipped.
pub fn parse_reactions(r: &Json) -> Vec<Reaction> {
    let list = if r.get("reactions").is_null() {
        r.as_array()
    } else {
        r.get("reactions").as_array()
    };
    list.iter()
        .filter(|x| x.at(&["type", "@type"]).str_or("") == "reactionTypeEmoji")
        .map(|x| Reaction {
            emoji: x.at(&["type", "emoji"]).str_or("").to_string(),
            count: x.get("total_count").as_i64().unwrap_or(0),
            mine: x.get("is_chosen").as_bool().unwrap_or(false),
        })
        .collect()
}

fn main_list_position(positions: &Json) -> Option<(i64, bool)> {
    list_position(positions, "chatListMain")
}

/// Every `chatListFolder` position: (folder id, order).
fn folder_positions(positions: &Json) -> Vec<(i64, i64)> {
    positions
        .as_array()
        .iter()
        .filter(|p| p.at(&["list", "@type"]).str_or("") == "chatListFolder")
        .map(|p| {
            (
                p.at(&["list", "chat_folder_id"]).as_i64().unwrap_or(0),
                p.get("order").as_i64().unwrap_or(0),
            )
        })
        .filter(|f| f.1 > 0)
        .collect()
}

fn archive_position(positions: &Json) -> Option<(i64, bool)> {
    list_position(positions, "chatListArchive")
}

fn list_position(positions: &Json, list: &str) -> Option<(i64, bool)> {
    positions
        .as_array()
        .iter()
        .find(|p| p.at(&["list", "@type"]).str_or("") == list)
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
        self.chat_list_in(false)
    }

    /// Main list, or the archive when `archived`.
    pub fn chat_list_in(&self, archived: bool) -> Vec<&Chat> {
        let key = |c: &Chat| if archived { c.archive_order } else { c.order };
        let mut v: Vec<&Chat> = self.chats.values().filter(|c| key(c) > 0).collect();
        v.sort_by(|a, b| key(b).cmp(&key(a)).then(a.id.cmp(&b.id)));
        v
    }

    pub fn stories(&self) -> &[StoryChat] {
        &self.stories
    }

    pub fn folders(&self) -> &[(i64, String)] {
        &self.folders
    }

    /// Chats of one folder, newest first, optionally filtered by title.
    pub fn chat_list_folder(&self, folder: i64, query: &str) -> Vec<&Chat> {
        let q = query.trim().to_lowercase();
        let order = |c: &Chat| c.folders.iter().find(|f| f.0 == folder).map_or(0, |f| f.1);
        let mut v: Vec<&Chat> = self
            .chats
            .values()
            .filter(|c| order(c) > 0 && (q.is_empty() || c.title.to_lowercase().contains(&q)))
            .collect();
        v.sort_by(|a, b| order(b).cmp(&order(a)).then(a.id.cmp(&b.id)));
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
        // Small playable animations are fetched for the newest messages only (data and RAM).
        let video = self.video_decoder;
        let recent = self.messages.len().saturating_sub(20);
        let mut want: Vec<i64> = self
            .messages
            .iter()
            .enumerate()
            .filter(|(i, m)| {
                m.media.file_id != 0
                    && ((m.media.kind == MediaKind::Photo && !self.no_auto_photos)
                        || (m.media.kind == MediaKind::Sticker && !m.media.animated)
                        || (m.media.animated
                            && *i >= recent
                            && m.media.anim.playable(video)
                            && m.media.size <= 3 * 1024 * 1024))
            })
            .map(|(_, m)| m.media.file_id)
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

    /// (user id, name) of saved contacts, sorted by name.
    pub fn contacts(&self) -> &[(i64, String)] {
        &self.contacts
    }

    pub fn set_contacts(&mut self, mut list: Vec<(i64, String)>) {
        list.sort_by_key(|(_, n)| n.to_lowercase());
        self.contacts = list;
    }

    /// Keep messages that were deleted on the server visible (marked) until the app closes.
    pub fn set_keep_deleted(&mut self, on: bool) {
        self.keep_deleted = on;
    }

    pub fn set_data_saver(&mut self, on: bool) {
        self.no_auto_photos = on;
    }

    pub fn set_video_decoder(&mut self, on: bool) {
        self.video_decoder = on;
    }

    pub fn video_decoder(&self) -> bool {
        self.video_decoder
    }

    pub fn keep_deleted(&self) -> bool {
        self.keep_deleted
    }

    pub fn pinned_message(&self) -> Option<&(i64, String)> {
        self.pinned_message.as_ref()
    }

    /// `getChatPinnedMessage` reply (a message, or an error object when nothing is pinned).
    pub fn set_pinned_message(&mut self, chat_id: i64, reply: &Json) -> Change {
        if self.open != Some(chat_id) {
            return Change::None;
        }
        self.pinned_message = if reply.kind() == "message" {
            let m = parse_message(reply);
            Some((m.id, self.reply_preview_text(&m)))
        } else {
            None
        };
        Change::Messages
    }

    pub fn connection(&self) -> Connection {
        self.connection
    }

    /// Unread messages in chats that are not muted (window title / badge).
    pub fn total_unread(&self) -> i64 {
        self.chats
            .values()
            .filter(|c| c.order > 0 && !c.muted)
            .map(|c| c.unread)
            .sum()
    }

    pub fn sessions(&self) -> &[ActiveSession] {
        &self.sessions
    }

    pub fn set_sessions(&mut self, mut list: Vec<ActiveSession>) {
        list.sort_by_key(|s| std::cmp::Reverse((s.current, s.last_active)));
        self.sessions = list;
    }

    pub fn storage(&self) -> (i64, i64) {
        self.storage
    }

    pub fn set_storage(&mut self, files: i64, database: i64) {
        self.storage = (files, database);
    }

    pub fn privacy(&self) -> [Audience; 4] {
        self.privacy
    }

    pub fn set_privacy(&mut self, which: usize, a: Audience) {
        if let Some(slot) = self.privacy.get_mut(which) {
            *slot = a;
        }
    }

    pub fn blocked(&self) -> &[(i64, String)] {
        &self.blocked
    }

    pub fn set_blocked(&mut self, list: Vec<(i64, String)>) {
        self.blocked = list;
    }

    pub fn me_name(&self) -> &str {
        &self.me_name
    }

    pub fn me_details(&self) -> &Details {
        &self.me_details
    }

    /// `getMe` reply.
    pub fn set_me(&mut self, user: &Json) {
        self.me = user.get("id").as_i64().unwrap_or(0);
        self.me_name = format!(
            "{} {}",
            user.get("first_name").str_or(""),
            user.get("last_name").str_or("")
        )
        .trim()
        .to_string();
        let uname = user.at(&["usernames", "editable_username"]).str_or("");
        self.me_details = Details {
            description: String::new(),
            username: if uname.is_empty() {
                String::new()
            } else {
                format!("@{uname}")
            },
            phone: user.get("phone_number").str_or("").to_string(),
        };
    }

    pub fn set_details(&mut self, chat_id: i64, d: Details) {
        self.details.insert(chat_id, d);
    }

    /// Chats whose title contains `query` (case-insensitive), in list order.
    pub fn search_chats(&self, query: &str) -> Vec<&Chat> {
        self.search_chats_in(false, query)
    }

    pub fn search_chats_in(&self, archived: bool, query: &str) -> Vec<&Chat> {
        let q = query.trim().to_lowercase();
        self.chat_list_in(archived)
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

    /// A message of the open chat by id.
    pub fn message(&self, id: i64) -> Option<&Message> {
        self.messages.iter().find(|m| m.id == id)
    }

    /// One-line preview of the message `m` replies to ("" if unknown / not loaded).
    pub fn reply_preview(&self, m: &Message) -> String {
        if m.reply_to == 0 {
            return String::new();
        }
        self.message(m.reply_to)
            .map_or_else(String::new, |r| self.reply_preview_text(r))
    }

    /// One-line description of a message (text, or a media label).
    pub fn reply_preview_text(&self, r: &Message) -> String {
        if r.text.is_empty() {
            match r.media.kind {
                MediaKind::Photo => "[Photo]".into(),
                MediaKind::Video => "[Video]".into(),
                MediaKind::File => format!("[File] {}", r.media.name),
                MediaKind::Voice => "[Voice message]".into(),
                MediaKind::Sticker => r.media.emoji.clone(),
                MediaKind::None => String::new(),
            }
        } else {
            r.text.clone()
        }
    }

    pub fn oldest_message_id(&self) -> Option<i64> {
        self.messages.iter().map(|m| m.id).filter(|&i| i > 0).min()
    }

    /// `getChatHistory` reply that continues *before* the loaded messages.
    /// Keeps up to twice the usual window and drops the newest side.
    pub fn set_history_older(&mut self, chat_id: i64, reply: &Json) -> usize {
        if self.open != Some(chat_id) {
            return 0;
        }
        let before = self.messages.len();
        for m in reply.get("messages").as_array() {
            if !m.is_null() {
                self.insert_keep_old(parse_message(m));
            }
        }
        self.messages.len().saturating_sub(before)
    }

    fn insert_keep_old(&mut self, msg: Message) {
        if msg.chat_id != self.open.unwrap_or(i64::MIN) {
            return;
        }
        match self.messages.binary_search_by(|x| x.id.cmp(&msg.id)) {
            Ok(i) => self.messages[i] = msg,
            Err(i) => self.messages.insert(i, msg),
        }
        if self.messages.len() > MAX_MESSAGES * 2 {
            self.messages.truncate(MAX_MESSAGES * 2);
        }
    }

    pub fn set_open(&mut self, chat: Option<i64>) {
        if self.open != chat {
            self.open = chat;
            self.pinned_message = None;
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
            title: if c.at(&["type", "@type"]).str_or("") == "chatTypeSecret" {
                format!("🔒 {}", c.get("title").str_or(""))
            } else {
                c.get("title").str_or("").to_string()
            },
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
            archive_order: archive_position(c.get("positions")).map_or(0, |p| p.0),
            folders: folder_positions(c.get("positions")),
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
                    c.archive_order = archive_position(pos).map_or(0, |p| p.0);
                    c.folders = folder_positions(pos);
                })
            }
            "updateChatPosition" => {
                let p = u.get("position");
                let list = p.at(&["list", "@type"]).str_or("");
                let (o, pin) = (
                    p.get("order").as_i64().unwrap_or(0),
                    p.get("is_pinned").as_bool().unwrap_or(false),
                );
                match list {
                    "chatListMain" => self.with_chat(chat_id, |c| {
                        c.order = o;
                        c.pinned = pin;
                    }),
                    "chatListArchive" => self.with_chat(chat_id, |c| c.archive_order = o),
                    "chatListFolder" => {
                        let fid = p.at(&["list", "chat_folder_id"]).as_i64().unwrap_or(0);
                        self.with_chat(chat_id, |c| {
                            c.folders.retain(|f| f.0 != fid);
                            if o > 0 {
                                c.folders.push((fid, o));
                            }
                        })
                    }
                    _ => Change::None,
                }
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
            "updateMessageInteractionInfo" => {
                let id = u.get("message_id").as_i64().unwrap_or(0);
                let reactions = parse_reactions(u.at(&["interaction_info", "reactions"]));
                let views = u
                    .at(&["interaction_info", "view_count"])
                    .as_i64()
                    .unwrap_or(0);
                match self
                    .messages
                    .iter_mut()
                    .find(|m| m.id == id && m.chat_id == chat_id)
                {
                    Some(m) => {
                        m.reactions = reactions;
                        m.views = views;
                        Change::Messages
                    }
                    None => Change::None,
                }
            }
            "updateChatActiveStories" => {
                let a = u.get("active_stories");
                let chat_id = a.get("chat_id").as_i64().unwrap_or(0);
                let ids: Vec<i64> = a
                    .get("stories")
                    .as_array()
                    .iter()
                    .filter_map(|s| s.get("story_id").as_i64())
                    .collect();
                self.stories.retain(|s| s.chat_id != chat_id);
                if chat_id != 0 && !ids.is_empty() {
                    self.stories.push(StoryChat {
                        chat_id,
                        order: a.get("order").as_i64().unwrap_or(0),
                        max_read: a.get("max_read_story_id").as_i64().unwrap_or(0),
                        ids,
                    });
                    self.stories.sort_by_key(|s| std::cmp::Reverse(s.order));
                }
                Change::Chats
            }
            "updateChatFolders" => {
                self.folders = u
                    .get("chat_folders")
                    .as_array()
                    .iter()
                    .map(|f| {
                        let name = f.get("name");
                        let name = name
                            .get("text")
                            .get("text")
                            .as_str()
                            .or(name.get("text").as_str());
                        (
                            f.get("id").as_i64().unwrap_or(0),
                            name.unwrap_or("").to_string(),
                        )
                    })
                    .collect();
                Change::Chats
            }
            "updatePoll" => {
                let poll = parse_poll_body(u.get("poll"));
                let mut changed = false;
                for m in self.messages.iter_mut().chain(self.search.iter_mut()) {
                    if m.poll.as_ref().is_some_and(|p| p.id == poll.id) {
                        m.poll = Some(poll.clone());
                        changed = true;
                    }
                }
                if changed {
                    Change::Messages
                } else {
                    Change::None
                }
            }
            "updateConnectionState" => {
                let c = match u.at(&["state", "@type"]).str_or("") {
                    "connectionStateReady" => Connection::Ready,
                    "connectionStateUpdating" => Connection::Updating,
                    "connectionStateWaitingForNetwork" => Connection::WaitingForNetwork,
                    _ => Connection::Connecting,
                };
                if c == self.connection {
                    Change::None
                } else {
                    self.connection = c;
                    Change::Chats
                }
            }
            "updateMessageEdited" => {
                let id = u.get("message_id").as_i64().unwrap_or(0);
                match self
                    .messages
                    .iter_mut()
                    .find(|m| m.id == id && m.chat_id == chat_id)
                {
                    Some(m) => {
                        m.edited = true;
                        Change::Messages
                    }
                    None => Change::None,
                }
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
                if self.keep_deleted {
                    let mut any = false;
                    for m in self.messages.iter_mut() {
                        if m.chat_id == chat_id && ids.contains(&m.id) && !m.deleted {
                            m.deleted = true;
                            any = true;
                        }
                    }
                    return if any { Change::Messages } else { Change::None };
                }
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
        // an archive position only sets the archive order, never the main one
        let ch = s.apply(&j(r#"{"@type":"updateChatPosition","chat_id":1,"position":{"list":{"@type":"chatListArchive"},"order":"1"}}"#));
        assert_eq!(ch, Change::Chats);
        assert_eq!(
            (s.chat(1).unwrap().order, s.chat(1).unwrap().archive_order),
            (99, 1)
        );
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
            summarize(&j(
                r#"{"@type":"messageLocation","location":{"latitude":23.8103,"longitude":90.4125}}"#
            ))
            .lines()
            .next()
            .unwrap(),
            "📍 23.81030, 90.41250"
        );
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

    #[test]
    fn archive_list_is_separate() {
        let mut s = Store::new();
        s.apply(&new_chat(1, "A", 10));
        s.apply(&new_chat(2, "B", 20));
        // move chat 1 to the archive: main position removed, archive position set
        s.apply(&j(r#"{"@type":"updateChatPosition","chat_id":1,"position":{"list":{"@type":"chatListMain"},"order":"0"}}"#));
        s.apply(&j(r#"{"@type":"updateChatPosition","chat_id":1,"position":{"list":{"@type":"chatListArchive"},"order":"7"}}"#));
        assert_eq!(
            s.chat_list().iter().map(|c| c.id).collect::<Vec<_>>(),
            vec![2]
        );
        assert_eq!(
            s.chat_list_in(true)
                .iter()
                .map(|c| c.id)
                .collect::<Vec<_>>(),
            vec![1]
        );
        assert_eq!(s.search_chats_in(true, "a").len(), 1);
    }

    #[test]
    fn replies_edits_forwards_and_reactions_are_parsed() {
        let mut s = Store::new();
        s.set_open(Some(1));
        s.apply(&j(&format!(
            r#"{{"@type":"updateNewMessage","message":{}}}"#,
            msg(3, 1, "original")
        )));
        let reply = r#"{"id":4,"chat_id":1,"date":4,"is_outgoing":true,"can_be_edited":true,"can_be_deleted_for_all_users":true,
            "edit_date":9,"forward_info":{"origin":{}},
            "reply_to":{"@type":"messageReplyToMessage","message_id":3},
            "interaction_info":{"reactions":{"reactions":[
               {"type":{"@type":"reactionTypeEmoji","emoji":"👍"},"total_count":2,"is_chosen":true},
               {"type":{"@type":"reactionTypeCustomEmoji","custom_emoji_id":"1"},"total_count":1}]}},
            "content":{"@type":"messageText","text":{"text":"answer"}}}"#;
        s.apply(&j(&format!(
            r#"{{"@type":"updateNewMessage","message":{reply}}}"#
        )));
        let m = s.message(4).unwrap().clone();
        assert_eq!(m.reply_to, 3);
        assert!(m.edited && m.forwarded && m.can_edit && m.can_delete_all);
        assert_eq!(
            m.reactions,
            vec![Reaction {
                emoji: "👍".into(),
                count: 2,
                mine: true
            }]
        );
        assert_eq!(s.reply_preview(&m), "original");
        s.apply(&j(r#"{"@type":"updateMessageInteractionInfo","chat_id":1,"message_id":4,"interaction_info":{"reactions":{"reactions":[]}}}"#));
        assert!(s.message(4).unwrap().reactions.is_empty());
    }

    #[test]
    fn older_history_extends_upwards_and_trims_newest() {
        let mut s = Store::new();
        s.set_open(Some(1));
        let page = |range: std::ops::RangeInclusive<i64>| {
            let list: Vec<String> = range.rev().map(|i| msg(i, 1, "x")).collect();
            j(&format!(r#"{{"messages":[{}]}}"#, list.join(",")))
        };
        s.set_history(1, &page(501..=540));
        assert_eq!(s.oldest_message_id(), Some(501));
        assert_eq!(s.set_history_older(1, &page(461..=500)), 40);
        assert_eq!(s.oldest_message_id(), Some(461));
        // loading far back keeps at most twice the window and drops the newest side
        for start in [361, 261, 161, 101] {
            s.set_history_older(1, &page(start..=start + 99));
        }
        assert_eq!(s.messages().len(), MAX_MESSAGES * 2);
        assert_eq!(s.messages().first().unwrap().id, 101);
        assert!(s.messages().last().unwrap().id < 540);
    }

    #[test]
    fn polls_stickers_views_and_connection() {
        let mut s = Store::new();
        s.set_open(Some(1));
        s.apply(&j(r#"{"@type":"updateNewMessage","message":{"id":5,"chat_id":1,"date":10,"is_outgoing":false,"interaction_info":{"view_count":1234},"content":{"@type":"messagePoll","poll":{"id":77,"question":{"text":"Tea?"},"options":[{"text":{"text":"Yes"},"voter_count":3,"vote_percentage":75,"is_chosen":true},{"text":{"text":"No"},"voter_count":1,"vote_percentage":25,"is_chosen":false}],"total_voter_count":4,"is_anonymous":false,"type":{"@type":"pollTypeRegular","allow_multiple_answers":true}}}}}"#));
        let m = s.message(5).unwrap();
        assert_eq!(m.views, 1234);
        assert!(m.text.is_empty());
        let p = m.poll.clone().unwrap();
        assert_eq!(
            (p.question.as_str(), p.options.len(), p.total_voters),
            ("Tea?", 2, 4)
        );
        assert!(p.options[0].chosen && p.multiple && !p.anonymous);
        s.apply(&j(r#"{"@type":"updatePoll","poll":{"id":77,"question":"Tea?","options":[{"text":"Yes","voter_count":9,"vote_percentage":90,"is_chosen":false}],"total_voter_count":10,"is_closed":true}}"#));
        let p = s.message(5).unwrap().poll.clone().unwrap();
        assert_eq!(
            (p.options[0].votes, p.closed, p.total_voters),
            (9, true, 10)
        );

        s.apply(&j(r#"{"@type":"updateNewMessage","message":{"id":6,"chat_id":1,"date":11,"content":{"@type":"messageSticker","sticker":{"emoji":"😀","width":512,"height":512,"format":{"@type":"stickerFormatWebp"},"sticker":{"id":40,"size":9000,"local":{}}}}}}"#));
        let st = &s.message(6).unwrap().media;
        assert_eq!(
            (st.kind, st.file_id, st.animated),
            (MediaKind::Sticker, 40, false)
        );
        assert!(
            s.pending_downloads().contains(&40),
            "static stickers are downloaded"
        );
        s.apply(&j(r#"{"@type":"updateNewMessage","message":{"id":7,"chat_id":1,"date":12,"content":{"@type":"messageSticker","sticker":{"emoji":"🎉","format":{"@type":"stickerFormatTgs"},"sticker":{"id":41,"local":{}}}}}}"#));
        assert!(s.message(7).unwrap().media.animated);
        assert_eq!(s.message(7).unwrap().media.anim, Anim::Tgs);
        assert!(
            !s.pending_downloads().contains(&41),
            "Lottie stickers have no system decoder and are not downloaded"
        );
        s.apply(&j(r#"{"@type":"updateNewMessage","message":{"id":8,"chat_id":1,"date":13,"content":{"@type":"messageAnimation","animation":{"mime_type":"video/mp4","animation":{"id":42,"size":5000,"local":{}}}}}}"#));
        assert_eq!(s.message(8).unwrap().media.anim, Anim::Mp4);
        assert!(!s.pending_downloads().contains(&42), "no video decoder yet");
        s.set_video_decoder(true);
        assert!(s.pending_downloads().contains(&42));

        assert_eq!(s.connection(), Connection::Ready);
        s.apply(&j(r#"{"@type":"updateConnectionState","state":{"@type":"connectionStateWaitingForNetwork"}}"#));
        assert_eq!(s.connection(), Connection::WaitingForNetwork);
        s.apply(&j(
            r#"{"@type":"updateConnectionState","state":{"@type":"connectionStateConnecting"}}"#,
        ));
        assert_eq!(s.connection(), Connection::Connecting);
    }

    #[test]
    fn unread_badge_ignores_muted_and_archived() {
        let mut s = Store::new();
        let chat = |id: i64, unread: i64, mute: i64, order: i64| {
            format!(
                r#"{{"@type":"updateNewChat","chat":{{"id":{id},"title":"c","unread_count":{unread},"notification_settings":{{"mute_for":{mute}}},"positions":[{{"list":{{"@type":"chatListMain"}},"order":{order}}}],"type":{{"@type":"chatTypePrivate","user_id":{id}}}}}}}"#
            )
        };
        s.apply(&j(&chat(1, 3, 0, 10)));
        s.apply(&j(&chat(2, 5, 999, 11)));
        s.apply(&j(&chat(3, 7, 0, 0)));
        assert_eq!(s.total_unread(), 3);
    }

    #[test]
    fn stories_track_unread_and_order() {
        let mut s = Store::new();
        s.apply(&j(r#"{"@type":"updateChatActiveStories","active_stories":{"chat_id":5,"order":10,"max_read_story_id":2,"stories":[{"story_id":1},{"story_id":2},{"story_id":3}]}}"#));
        s.apply(&j(r#"{"@type":"updateChatActiveStories","active_stories":{"chat_id":6,"order":20,"max_read_story_id":7,"stories":[{"story_id":7}]}}"#));
        assert_eq!(s.stories()[0].chat_id, 6, "highest order first");
        let five = s.stories().iter().find(|x| x.chat_id == 5).unwrap();
        assert_eq!((five.next_id(), five.unread()), (Some(3), true));
        let six = &s.stories()[0];
        assert_eq!((six.next_id(), six.unread()), (Some(7), false));
        s.apply(&j(r#"{"@type":"updateChatActiveStories","active_stories":{"chat_id":6,"order":0,"stories":[]}}"#));
        assert_eq!(s.stories().len(), 1, "expired stories disappear");
    }

    #[test]
    fn folders_follow_their_own_positions() {
        let mut s = Store::new();
        s.apply(&j(r#"{"@type":"updateChatFolders","chat_folders":[{"id":3,"name":{"text":{"text":"Work"}}},{"id":4,"name":{"text":{"text":"Family"}}}]}"#));
        assert_eq!(
            s.folders(),
            &[(3, "Work".to_string()), (4, "Family".to_string())]
        );
        s.apply(&j(r#"{"@type":"updateNewChat","chat":{"id":9,"title":"Sam","type":{"@type":"chatTypeSecret","secret_chat_id":4,"user_id":9}}}"#));
        assert_eq!(s.chat(9).unwrap().title, "🔒 Sam");
        assert_eq!(s.chat(9).unwrap().kind, ChatKind::Private(9));
        s.apply(&j(r#"{"@type":"updateNewChat","chat":{"id":1,"title":"Boss","positions":[{"list":{"@type":"chatListMain"},"order":"5"},{"list":{"@type":"chatListFolder","chat_folder_id":3},"order":"9"}],"type":{"@type":"chatTypePrivate","user_id":1}}}"#));
        s.apply(&j(r#"{"@type":"updateNewChat","chat":{"id":2,"title":"Mum","positions":[{"list":{"@type":"chatListMain"},"order":"7"}],"type":{"@type":"chatTypePrivate","user_id":2}}}"#));
        assert_eq!(
            s.chat_list_folder(3, "")
                .iter()
                .map(|c| c.id)
                .collect::<Vec<_>>(),
            vec![1]
        );
        assert!(s.chat_list_folder(4, "").is_empty());
        s.apply(&j(r#"{"@type":"updateChatPosition","chat_id":2,"position":{"list":{"@type":"chatListFolder","chat_folder_id":3},"order":"12"}}"#));
        assert_eq!(
            s.chat_list_folder(3, "")
                .iter()
                .map(|c| c.id)
                .collect::<Vec<_>>(),
            vec![2, 1]
        );
        s.apply(&j(r#"{"@type":"updateChatPosition","chat_id":2,"position":{"list":{"@type":"chatListFolder","chat_folder_id":3},"order":"0"}}"#));
        assert_eq!(s.chat_list_folder(3, "mum").len(), 0);
        assert_eq!(s.chat_list_folder(3, "BOS").len(), 1);
    }

    #[test]
    fn entities_link_preview_deleted_and_pinned() {
        let mut s = Store::new();
        s.set_open(Some(1));
        s.apply(&j(r#"{"@type":"updateNewMessage","message":{"id":5,"chat_id":1,"date":10,"content":{"@type":"messageText","text":{"text":"hi example.com bold","entities":[{"offset":3,"length":11,"type":{"@type":"textEntityTypeUrl"}},{"offset":15,"length":4,"type":{"@type":"textEntityTypeBold"}}]},"link_preview":{"url":"https://example.com","site_name":"Ex","title":"Example","description":{"text":"A site"}}}}}"#));
        let m = s.message(5).unwrap();
        assert_eq!(m.entities.len(), 2);
        assert_eq!(
            (m.entities[0].kind, m.entities[0].offset, m.entities[1].kind),
            (EntityKind::Url, 3, EntityKind::Bold)
        );
        assert_eq!(
            crate::text::links(&m.text, &m.entities),
            vec!["https://example.com"]
        );
        let lp = m.link.clone().unwrap();
        assert_eq!(
            (lp.title.as_str(), lp.description.as_str()),
            ("Example", "A site")
        );

        // normal delete removes; with keep_deleted the message stays, marked
        s.apply(&j(r#"{"@type":"updateNewMessage","message":{"id":6,"chat_id":1,"date":11,"content":{"@type":"messageText","text":{"text":"x"}}}}"#));
        s.set_keep_deleted(true);
        let ch = s.apply(&j(
            r#"{"@type":"updateDeleteMessages","chat_id":1,"message_ids":[6],"is_permanent":true}"#,
        ));
        assert_eq!(ch, Change::Messages);
        assert!(s.message(6).unwrap().deleted);
        s.set_keep_deleted(false);
        s.apply(&j(
            r#"{"@type":"updateDeleteMessages","chat_id":1,"message_ids":[5],"is_permanent":true}"#,
        ));
        assert!(s.message(5).is_none());

        assert_eq!(s.set_pinned_message(1, &j(r#"{"@type":"message","id":9,"chat_id":1,"date":1,"content":{"@type":"messageText","text":{"text":"Rules"}}}"#)), Change::Messages);
        assert_eq!(s.pinned_message().unwrap().1, "Rules");
        s.set_pinned_message(1, &j(r#"{"@type":"error","code":404}"#));
        assert!(s.pinned_message().is_none());
    }
}
