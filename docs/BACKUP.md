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
* It checks when Cloudora is opened and every 10 minutes while the process lives. On Android, with
  automatic backup on, a foreground service (notification) keeps the process alive so it keeps
  running with the screen off; Windows keeps running in the tray. If you swipe the app away or the
  phone kills it, backup waits until you open the app again. A WorkManager job was considered and
  not built: it would need a second TDLib instance in a background isolate, which conflicts with
  the running one.
* A file counts as "queued" when it enters the upload queue. If an upload then fails for good, use
  Transfers -> Retry.
* Android 13+ lets the app read photos and videos only (permission asked when you switch it on);
  other file types in custom folders may be unreadable.
* The settings and history are removed when you sign out.
