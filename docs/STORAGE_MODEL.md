# Storage model and file index (Phase 2)

## Where files live in Telegram (ADR-5)

Cloudora keeps uploaded files as **documents in one private channel titled
"Cloudora"** that only the user can see. This keeps the user's Saved Messages
and chats untouched and gives re-indexing one well-defined place to read.

* The channel id is recorded in the local index (`meta.storage_chat_id`).
* The channel is created **only on explicit request** (`createStorageChat`) and
  never automatically. If the recorded channel disappears, listing fails with
  `StorageChatMissingException`; nothing is recreated behind the user's back.
* After a reinstall, `discoverCandidates` lists channels titled "Cloudora" and
  the user confirms one (`adoptStorageChat`).
* Telegram's real size/rate limits are **not** asserted here; they are checked
  from official sources in Phase 3.

The Files tab (Phase 3) offers *Create private channel* and *Find an existing
channel*; both need a tap. See `TRANSFERS.md` for uploads and downloads.

## Virtual folders

Folders exist only in the local SQLite index. They are not Telegram objects, so
renaming, moving or removing a folder changes local rows only. Removal has two
modes: move contents to the parent (name clashes get `name (2)`), or send the
subtree's files to the local trash. **No code path in the index can delete or
edit a Telegram message**: `RemoteIndexSource` only reads, and the repositories
have no remote handle.

Sibling names are unique case-insensitively (SQLite `NOCASE`, ASCII only).
Names may not contain `/`, `\`, control characters, be empty, `.`/`..`, or
exceed 255 characters.

## Schema (version 1, `PRAGMA user_version`)

| Table | Purpose |
|---|---|
| `folders` | id, parent_id, name, timestamps; unique (parent, name NOCASE) |
| `files` | id, folder_id, name, size, mime, remote chat/message id, remote unique id, `state` (present/missing), `trashed_at`, `trashed_from_folder_id`; unique (chat, message) and unique live name per folder |
| `meta` | key/value (storage chat id) |

Migrations are an ordered list, each step in its own transaction. A database
from a newer app is refused unmodified. Foreign keys are enforced and have no
cascade, so a bug cannot silently delete rows.

## Reconciliation rules

Telegram's document list is read page by page (`searchChatMessages`, document
filter) and compared with the index:

* new remote file -> new record, placed by its caption path or at the root;
* known file -> only size/MIME/unique id are refreshed; the user's local
  placement and name always win;
* absent from a **complete** listing -> `missing` (record kept, comes back if
  the message returns); an incomplete or failed listing marks nothing;
* records are never hard-deleted by reconciliation.

## Recovery and export

Caption format for uploads (written in Phase 3): `cloudora:v1 {"p":"/Docs/Work"}`.
A fresh install can rebuild folders and placements from Telegram alone.
User-only arrangement (renames, trash, empty folders) is saved by
**export/import**: a versioned JSON file with folder paths and message ids, no
credentials. Import after reconciling restores the layout; entries with no
matching message are reported, never invented. Names are private data, so keep
the export like any personal document.

## Account switching

The index belongs to one Telegram account. It is deleted together with the TDLib
data on sign-out (`createTelegramGateway`'s `deleteLocalData`).

## Honest status

Written, **not executed**: no Flutter/Dart SDK in the authoring environment.
The `sqlite3` 3.x package loads SQLite through Dart build hooks; the first CI
run must confirm it works in `flutter test`, the Android APK and the Windows
build. Real Telegram behaviour of `createNewSupergroupChat`,
`searchChatMessages` paging and `searchChatsOnServer` is verified only against
the TDLib schema and a scripted fake; the live test does not cover it yet.
Repositories are synchronous SQLite behind `Future`s on the UI isolate: fine for
thousands of rows, to be revisited with pagination in Phase 4.
