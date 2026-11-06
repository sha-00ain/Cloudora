# Chat (Cloudora, `full` edition)

The `full` edition adds a **Chats** tab to the Drive. The Drive-only build contains no chat UI
(`AppEdition.hasChat` is false) and is unchanged.

## What it does
* Lists your main chat list (people, groups, channels, Saved Messages); secret chats and archived
  chats are not shown.
* Shows messages, sends text and files, replies, copies text, deletes **your own** messages for everyone.
* Channels are read-only.
* Photos / videos show Telegram's own previews; open them in the app, other files in the system app.
* The Cloudora storage channel is hidden everywhere in the chat, so files in the drive cannot be
  changed or deleted from here.

## Not built (deliberately)
* **Ghost mode** (hiding read receipts / online status) and **keeping deleted messages locally**:
  these work against what other people expect from Telegram and may conflict with Telegram's API
  terms. They will not be added until the current terms have been checked and allow it.
* **Saving protected content** (channels that forbid saving or forwarding): never.
* Secret chats, calls, stories, stickers sending, polls: out of scope for the lightweight client.

## Technical notes
* `lib/domain/chat/` models and the `ChatGateway` port; `lib/integrations/telegram/tdlib_chat_*`
  is the TDLib implementation; `lib/features/chat/` controllers and UI.
* TDLib field names were taken from the published documentation; confirm on a device (checklist below).
