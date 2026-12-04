# File management (Phase 4)

## Data
Schema v3 adds `files.starred`, `files.last_opened_at`, `tags` (unique, case-insensitive
name) and `file_tags` (cascades when a file or tag is deleted). Tags and stars are
local only; they are not stored on Telegram and are lost with the local database
(the snapshot export does not carry them yet).

## Queries
`FileQuery` is turned into one SQL statement by `SqliteFileRepository.query`. Text
is matched literally (`%`, `_`, `\` escaped) against file and tag names. Category SQL
is generated from the same extension lists as `categoryOf` (a test compares them).

## Trash and deletion
- Move to trash / restore: local index only.
- `TrashService.purgeFromTelegram` is the only code that calls
  `RemoteMessageDeleter` (TDLib `deleteMessages`, `revoke: true`). It refuses files
  that are not in the trash, deletes in chunks of 100, and forgets local rows only
  after success.
- Removing a virtual folder never deletes messages.
- "Remove from index" (Missing collection) drops rows of files already gone.

## Preview
Images up to 25 MB and text up to 256 KB are fetched via `downloadFile` into
TDLib's cache, shown, then released. Larger or other types show a notice and a
download button. Opening a preview updates "Recent".

## Layout
>= 840 px: collections/tags side panel; otherwise a chip row.

## Sharing (Phase 10)
* **Share** is in a file's menu, a folder's menu, the batch-selection menu and the viewer.
* Pick one or more recipients: people, groups, or Saved Messages (search by name). Broadcast
  channels are not offered (only admins could post there).
* A folder sends every file inside it, all levels deep. Trashed files and files missing on Telegram
  are skipped.
* Files are **forwarded as copies without their caption**: recipients do not see the private
  storage channel, and the folder path stored in the caption is not leaked. They arrive as sent by
  you. Telegram limits one forward call to 100 messages; larger selections are sent in batches.
* Sharing never changes your drive. Recipients get ordinary Telegram files (they can open them in
  any Telegram app); Cloudora does not give them access to your channel.

## Tools added in Phases 18 and 19
* **Duplicate finder**: same name (any case) and same size; contents are not compared. Extras go to
  the local trash only after a confirmation; Telegram messages are untouched.
* **Rename files**: find / replace, prefix / suffix, numbering; the preview blocks clashes with files
  in the same folder, clashes inside the batch and invalid names.
* **Storage analytics**: computed from the local index only.
* **Music player**: audio files in name order; previous / next / shuffle / repeat; no background
  playback.
* **Transfer queue**: summary, retry failed, cancel all.

## Phases 21 to 23

* **Import** reads documents of other chats into `Imported/<chat>`; read-only, never deleted remotely.
* **Integrity check** compares the index with Telegram (missing, size 0) and can drop missing rows.
* **Notes** are local, up to 2000 characters per file.
* **Vault** files end in `.cvault`; see SECURITY.md for what is and is not protected.
* **Upload from a link** accepts public http/https links up to 2 GB.
* **Folder rules** (extension, category or name) move top-level files on request; first match wins; only the local index changes.
* **Queue**: pause holds back new transfers (running ones continue; resets on restart), parallel limit 1 to 4 is remembered.
