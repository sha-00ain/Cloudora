# Auto backup

Available in Cloudora Drive and in Cloudora (Drive + Chat): Drive tab -> Home -> "Auto backup".

* Pick folders to back up. Android offers the camera (DCIM) and Pictures folders; Windows and
  Android also have "Choose a folder".
* New or changed files are uploaded to the Drive folder `Backups/<chosen folder>/<subfolders>`.
* Files are compared by path, size and modification time. Hidden files (names starting with a dot),
  empty files and files changed in the last 30 seconds are skipped.
* Nothing is ever deleted: removing a photo from the phone does not remove it from the Drive, and
  the backup never deletes anything in Telegram.
* "Back up everything again" forgets which files were already queued.

## Limits (honest)
* It runs only while Cloudora is open, when you come back to it, and every 10 minutes while it
  stays open. Android does not let an ordinary app watch folders or run reliably in the
  background, so there is no backup while the app is closed. A background mode would need
  WorkManager and has not been built or tested.
* A file counts as "queued" when it enters the upload queue. If an upload then fails for good, use
  Transfers -> Retry.
* Android 13+ lets the app read photos and videos only (permission asked when you switch it on);
  other file types in custom folders may be unreadable.
* The settings and history are removed when you sign out.
