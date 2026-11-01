# Uploads, downloads and the transfer manager (Phase 3)

## Flow

**Upload**: pick files (system picker) -> `TransferManager.enqueueUpload` ->
queued in SQLite -> when a slot is free, TDLib `sendMessage` with
`inputFileLocal(path)` into the private "Cloudora" channel -> on success the file
is added to the index in the folder being viewed (name clash -> `name (2)`).
The caption `cloudora:v1 {"p":"/Folder/Sub"}` records the folder so a reinstall
can rebuild the layout (dropped if it would exceed Telegram's caption limit).

**Download**: file menu -> `enqueueDownload` -> TDLib `getMessage` (fresh file id)
-> `downloadFile` (synchronous, 12 h limit, progress from `updateFile`) into
TDLib's cache -> OS copy to `<name>.part` in the download folder -> rename to the
final name -> TDLib cache copy deleted (`deleteFile`). An existing file is never
overwritten (`name (2).ext`). Windows: `Downloads\Cloudora`. Android: the app's
own external folder `.../Downloads/Cloudora` (no storage permission; sharing to
public folders comes with previews/sharing in Phase 4).

## Guarantees

* **No file is read into Dart memory.** TDLib streams uploads from the path;
  downloads are copied by the OS.
* **At most 2 transfers run at once** (uploads and downloads share the limit);
  the rest wait in the database, oldest first.
* **Duplicate submissions are impossible while active**: a unique database index
  on the dedupe key (`up|path|folder`, `down|fileId`).
* **Nothing is faked**: a transfer succeeds only after Telegram confirms the
  upload (`updateMessageSendSucceeded`) or the file is on disk after the copy.
* **Cancel** a queued transfer: never starts. Cancel a running upload: the
  *unsent* local message is deleted (TDLib's only cancellation path); a message
  that already reached Telegram has a different id and is never touched. Cancel
  a running download: `cancelDownloadFile`.
* **Retry**: network and flood-wait failures are retried automatically twice
  (waiting the time Telegram asks for); everything else waits for the user.
  Retry is also available for failed, cancelled and interrupted transfers.
* No code in the index/transfer layer deletes a message that was already sent.

## Honest limitations

* **Resumption**: TDLib keeps its own partial download/upload state and may
  continue it, but Cloudora does not rely on that. After the app is closed,
  running/queued transfers become **interrupted** and restart from the
  beginning when the user retries. Large files therefore re-transfer.
* **Interrupted uploads can leave a file on Telegram**: if the app closed just
  as the upload finished, the file may already be in the channel. Use *Refresh*
  before retrying; otherwise a duplicate is possible. Cloudora cannot detect a
  duplicate before uploading (no content hash is known before Telegram has it).
* **Android picker**: the plugin copies the chosen file into the app cache and
  hands back that path, so a large upload briefly needs the same free space.
* **Network loss**: TDLib itself waits for the network and continues. Cloudora
  only fails a transfer when TDLib reports a definitive error.
* **Size limits are Telegram's**: Telegram has announced up to 2 GB per file for
  regular accounts and 4 GB with Premium
  ([Telegram blog](https://telegram.org/blog/700-million-and-premium)). Cloudora
  does not enforce a limit; it shows Telegram's refusal. Limits can change.
* **Progress for uploads** comes from TDLib's `uploaded_size`; it can pause
  while TDLib prepares or encrypts.
* Files are stored as Telegram *documents*. Cloud chats are not end-to-end
  encrypted (see SECURITY.md).

## Failure kinds shown to the user

network, rate limited, rejected by Telegram, local file unreadable, storage
(disk full / not writable), file gone from Telegram, unknown. Only the error
*type* or Telegram's short error text is stored, never paths from exceptions.

## Not verified yet

Written without a Dart/Flutter SDK and never run against real Telegram: exact
TDLib error strings, update ordering and cancel behaviour are matched to the TDLib
schema and to a scripted fake, nothing more. The first real upload/download on a
device is the true test. `file_picker` 10.x and `sqlite3` 3.x are new native
dependencies; the first CI run must confirm they build on Android and Windows.
