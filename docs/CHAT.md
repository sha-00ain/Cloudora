# Chat (Cloudora, `full` edition)

The `full` edition adds a **Chats** tab to the Drive. The Drive-only build contains no chat UI
(`AppEdition.hasChat` is false) and is unchanged.

## What it does
* Lists your main chat list (people, groups, channels, Saved Messages); secret chats appear with a lock; archived
  chats are under the archive button.
* Shows messages, sends text and files, replies, copies text, deletes **your own** messages for everyone.
* Channels are read-only.
* Photos / videos show Telegram's own previews; open them in the app, other files in the system app.
* The Cloudora storage channel is hidden everywhere in the chat, so files in the drive cannot be
  changed or deleted from here.

## Also in the chat
* **Save to Drive**: long-press (or right-click) a file, photo or video and choose it; the file is
  uploaded into the Drive folder `From chat`.
* **Edit** your own text messages, and **search** inside a chat (magnifier in the chat header).

## Not built (deliberately)
Telegram's API Terms of Service (https://core.telegram.org/api/terms, section 1.4) forbid, for
third-party apps: tampering with message read status ("ghost mode"), preventing typing status from
being sent, preventing last-seen/online status from showing correctly, and preventing
self-destructing content from disappearing. Therefore Cloudora has **no ghost mode, no hidden
typing/online status and no retention of self-destructing messages**, and will not get them.
* **Keeping ordinary deleted messages locally**: the Terms do not mention it, but it works against
  what the other person expects when they delete a message, so it is not built either.
* **Saving protected content** (channels that forbid saving or forwarding): never.
* Calls, stories, mini apps, sending stickers / GIFs / location, report: not built (see FEATURE_COVERAGE.md).
* Phases 26-31 added: translate, save to Saved Messages, repeating scheduled messages, polls and contact cards, bot commands,
  group / channel info and admin basics, secret chats, notification defaults per chat type.

## Chat actions and scheduled messages (Phase 20)
* Long-press a chat: mute (1 h / 8 h / 2 days / until unmuted), unmute, pin, unpin. Muting reads the
  chat's current notification settings and changes only the mute time, because Telegram's setter
  replaces the whole settings object.
* Scheduled messages are Telegram's own: `sendMessage` with `messageSchedulingStateSendAtDate`,
  listed with `getChatScheduledMessages`, deleted with `deleteMessages`. The server sends them, so
  the app need not be running. Text only; 1 minute to 1 year ahead (checked before asking Telegram).
* Not done: archive, mark as unread, scheduling media, "send when online".

## Technical notes
* `lib/domain/chat/` models and the `ChatGateway` port; `lib/integrations/telegram/tdlib_chat_*`
  is the TDLib implementation; `lib/features/chat/` controllers and UI.
* TDLib field names were taken from the published documentation; confirm on a device (checklist below).

## Phase 24
Reactions, forward, pin, archive, mark unread, clear history, drafts, auto-delete timer, search filters,
export (text / HTML) and link / file warnings are in the chat client. Reactions use Telegram's emoji reactions
(one per user without Premium); a new choice replaces the old one. Drafts are saved by Telegram when you leave
a chat. Export writes message text and file names only, newest 5000 messages. Report, contact sync control,
translation and notification settings are planned for Phase 26.
