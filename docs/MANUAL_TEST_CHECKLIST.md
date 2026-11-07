# Manual test checklist (Phases 0-7)

Nothing here has been run by the author. Tick as you go; report failures with the
step number, platform, and what you saw. Never paste codes, passwords, api_hash or
session files.

Platforms: **A** = Android phone, **W** = Windows 10 PC. Language: repeat the
starred (*) items once in Bangla.

## 0. Build and install
1. CI is green: validate, workflow-lint, android, windows.
2. W: unzip the Windows artifact, run `cloudora.exe` on a PC without Visual Studio.
3. A: install the APK (allow unknown sources), app opens.
4. CI run with `embed_credentials` ticked (private repo only): welcome screen shows no
   "credentials missing" message.

## 1. Sign-in (Phase 1)
1. Welcome screen text is readable. *
2. Phone: wrong format is rejected; correct number accepted; country picker works.
3. Code: login code arrives in Telegram; wrong code shows an error; correct code proceeds.
4. Resend: the resend button is disabled during the cooldown, then works.
5. 2FA (if enabled): wrong password rejected; correct accepted.
6. Close and reopen the app: still signed in, no new code asked.
7. Account tab: shows account; sign out asks for confirmation; after sign-out the
   welcome screen appears and signing in again works.
8. Settings: theme System/Light/Dark switch live; language English/Bangla switch live. *
9. Close and reopen: theme and language are remembered (Phase 5).

## 2. Index and folders (Phase 2)
1. Files tab, first run: setup screen explains the private channel; nothing created yet.
2. Tap "Create private channel": a private channel "Cloudora" appears in Telegram.
3. Reinstall / sign out and in: "Find existing channel" lists it; adopting works.
4. New folder, nested folder, rename, duplicate name (case differs) is rejected.
5. Remove folder: both options (move contents up / trash contents). No Telegram message
   is deleted by either.
6. In Telegram, post a file into the channel by hand; Refresh brings it into the list.
7. Delete that message in Telegram; Refresh marks the file "Missing on Telegram" (not removed).

## 3. Transfers (Phase 3)
1. Upload a small file (picker): appears in Transfers sheet with progress, then in the list;
   in Telegram it is in the channel with a `cloudora:v1` caption.
2. Upload several files at once; upload the same file twice quickly: duplicate is refused.
3. Upload a large file (hundreds of MB): progress moves; app stays responsive. Note the size
   limit you hit, if any (2 GB regular / 4 GB Premium per Telegram's statement).
4. Cancel a running upload: it stops; nothing half-finished remains in the channel.
5. Download a file: appears in `Downloads\Cloudora` (W) or the app's Downloads folder (A);
   open it and compare with the original.
6. Download a name that already exists: a "name (2)" copy is made, nothing overwritten.
7. Turn off the network during a transfer: it retries / fails with a clear reason; Retry works.
8. Kill the app during a transfer, reopen: transfer is shown as interrupted and can be retried.

## 4. File management (Phase 4)
1. Search by part of a name, by a tag name; `%` and `_` are searched literally.
2. Sort by each option and flip direction; filter by each type and by Starred only.
3. Star / unstar a file; Starred collection shows it.
4. Add a tag from the file menu; tag appears in the list and in the side panel/chips;
   rename and delete the tag (files stay).
5. Long-press to select; select all; star, tag, move (folder picker), download, trash in batch.
6. Collections: Recent, Images, Documents, Videos, Audio, Archives, Large, Downloaded,
   Missing, Trash each show sensible files.
7. Tap a picture: preview opens; a text/.md/.json file: text preview; a zip: "no preview"
   with download; a huge picture: "too large". Opened files appear in Recent.
8. Trash: move to trash then Restore returns it to its folder. Trashed file is still in Telegram.
9. Delete forever asks for confirmation; after confirming, the message disappears in Telegram
   and the file leaves the list. Cancel does nothing.
10. Empty trash works; "Remove from index" in Missing collection removes only the local row.
11. Grid/list toggle. W: window wider than ~840 px shows a side panel; narrower shows chips.

## 5. Platform polish (Phase 5)
1. A: from the gallery or a file manager use Share -> Cloudora: the file uploads into the open
   folder (also when the app was closed). Share two files together.
2. W: drag one and several files onto the window: highlight shows, uploads start.
3. W keyboard: Ctrl+F, Ctrl+A, Delete, Shift+Delete (in Trash), Esc, F5, Ctrl+N, Ctrl+U,
   Alt+Up, F1 list.
4. Offline: switch on airplane mode / unplug network: banner "You're offline", saved list still
   browsable; reconnect: banner disappears and the list refreshes.
5. Storage and cache dialog (menu): shows a size; Clear cache works; refused during a transfer;
   downloaded files and Telegram files are untouched.
6. Themes: Light and Dark look right on every screen; OS high-contrast mode (W) is applied.
7. Resize the Windows window from tiny to maximised: no overflowing/cut-off controls.
8. A: large system font size (Settings -> Display) and Bangla: nothing is clipped.
9. Screen reader (TalkBack / Narrator): buttons have names; banners are announced.
10. Error and empty states: empty folder, no search results, empty trash, failed load (Try again).

## 6. Reliability and security (Phase 6)
1. Database recovery: close the app, replace `...\index\cloudora_index.db` (Windows:
   `%APPDATA%` app-support folder) with a text file, start the app: files list rebuilds after
   refresh and a notice says it was reset; a `.corrupt-*` copy exists next to it.
2. Different account: sign out is the normal path; to test the revoked-session path, in
   Telegram -> Settings -> Devices terminate the Cloudora session, reopen the app (sign-in
   screen appears), sign in with a *different* account: it must not show the first account's files.
3. Same account after session termination: sign in again, your files and tags are still there.
4. Large list: if you have thousands of files in the channel, Refresh and scroll/search; note
   how long refresh takes and whether scrolling stutters (report device and count).
5. Upload from the Starred/Tags view: file lands at top level (All files).
6. Memory/startup (optional): note cold-start time and, in Task Manager / Android settings,
   memory after browsing a big list; report numbers with the device model.
7. Network drop in the middle of delete-forever: no file disappears from the list unless it is
   also gone from Telegram.
8. CI logs: the `perf:` lines of the test step appear; paste them if anything looks slow.

## 7. Release readiness (Phase 7)
1. Icon: Android launcher and Windows exe/taskbar show the teal cloud icon.
2. Settings -> About shows version 0.7.0; Android Settings -> Apps shows 0.7.0.
3. Run the **Release** workflow (version 0.7.0, create_draft_release ticked, embed_credentials as
   needed): the gate passes only if CI was green on that commit; a wrong version fails at once.
4. The run produces `cloudora-release-0.7.0` with the APK, ZIP, SHA256SUMS, notices and notes;
   `sha256sum -c SHA256SUMS` passes after download.
5. With signing secrets set: log shows "Verifies" and a certificate fingerprint; without: the APK
   is named `-DEBUG-SIGNED` and the draft is marked pre-release.
6. Draft release on GitHub looks right (notes, files). Do NOT publish unless you mean to.
7. Install the signed APK on a phone that has the debug-signed one: Android refuses (different
   signature); after uninstall it installs. Windows ZIP unpacks and runs on a clean PC.
8. Read `docs/PRIVACY.md`, `docs/TERMS.md`, `docs/TELEGRAM_API_COMPLIANCE.md` once and confirm
   they match what you want to promise; the first two are drafts for a lawyer.

## Phase 8 - Drive viewer
1. Upload a short video, a song (mp3), a PDF, a .docx and a large image. All five uploads must finish.
2. Open the video: it must start before the download is complete; drag the seek bar to the middle: playback resumes from there.
3. Open the song: it plays; if not, copy the red error text from the screen and report it.
4. Open the PDF: pages show; scroll and zoom work.
5. Open the .docx: it opens in Word / the default app (Windows) or an app chooser (Android).
6. Images and videos show thumbnails in the list and in the grid after a few seconds; other types keep icons.
7. In the viewer press the Next / Previous arrows (or PageDown / PageUp): it moves through the previewable files of the current list.
8. The (i) button shows name, size, type and date.
9. Close a video viewer, then Storage and cache: the cache must not keep growing after each viewing.

## Phase 9 - Editions and licence
1. Android: the app is called "Cloudora Drive"; it installs next to any older "Cloudora" test build (different id) and you sign in again.
2. Windows: the window title is "Cloudora Drive"; a new data folder `%APPDATA%\...\Cloudora Drive` appears after the first start.
3. After signing in, "Find an existing channel" lists your old Cloudora channel; adopting it shows your files.
4. About / LICENSE in the repository shows Apache-2.0.

## Phase 10 - Sharing
1. Open a file's menu, choose Share, search a friend by name, tick them, press Send: the friend receives the file in Telegram (as a normal file, no caption, no channel name).
2. Select three files (long-press), menu, Share, tick two chats (one person, one group): both chats get all three.
3. Share a folder that contains sub-folders: the recipient gets every file inside; files in the trash or marked missing are not sent.
4. Share to Saved Messages: it appears under the label "Saved Messages".
5. Share from the viewer (share icon).
6. Turn off the network and try: you get a clear "could not send" message and nothing changes in your drive.
7. Confirm your drive is unchanged afterwards and the storage channel is not listed as a recipient.
8. Share 150 files to one chat: all arrive (sent in batches).


## Phase 11 + 12 - Chat (full edition only; run the workflow with `edition: full`)
1. The app is called "Cloudora" (id `com.cloudora.app`) and installs next to Cloudora Drive.
2. After sign-in a Chats tab appears; your chats load, sorted like Telegram (pinned first). Saved Messages shows as "Saved Messages".
3. The "Cloudora" storage channel is NOT in the list. Archived and secret chats are not listed.
4. Search filters by title. Unread badges match Telegram; muted chats show a speaker-off icon and do not count in the tab badge.
5. Open a chat: latest messages at the bottom, scrolling up loads older ones, day headings (Today / Yesterday / date).
6. Send a text message from the app: it appears in the official Telegram app; reply to a message works and shows the quoted text.
7. Send a message from another device: it appears live and the chat is marked read.
8. Long-press (Android) / right-click (Windows) a message: Copy works; Delete shows only on your own messages, asks for confirmation and removes it for everyone.
9. Attach a photo, a video and a document: all arrive in Telegram.
10. Received photos show a preview; tap opens it full screen (pinch to zoom). A video opens in the player, an audio file plays, a .pdf/.docx opens in the system app.
11. In a channel the composer is replaced by a read-only note.
12. Wide window (Windows): list left, conversation right. Narrow: tap opens a page with a back arrow.
13. Offline: the list / conversation show "Could not load." with Try again; sending shows "Message not sent."
14. Bangla: switch language in Settings; the new labels read naturally (report any that do not).
15. In the Drive-only build there is no Chats tab.

## Phase 13 - two apps, Drive home, backup, chat extras
1. Run CI: both artifacts exist for Android and Windows (`cloudora-drive-*`, `cloudora-full-*`). Install both APKs on one phone: "Cloudora Drive" and "Cloudora" side by side.
2. Drive tab opens on **Home**: storage summary, category cards with counts, recent files, folders. Tap Images/Videos/... opens that category; "All files" shows the folder tree; Home returns.
3. Narrow and wide windows: Home entry in the chip row (phone) / side panel (Windows). No overflow errors.
4. Auto backup: Home -> Auto backup -> switch on (Android asks for photo access). Add the camera folder. Take a photo, wait up to a minute or tap "Back up now": it appears in Drive -> All files -> Backups -> DCIM... Switching off stops it. Deleting the photo on the phone does not delete it from the Drive.
5. Backup on Windows: choose a folder with a few files; they upload under Backups/<name>. Re-run: nothing is uploaded twice. "Back up everything again" re-queues.
6. Drive build has no Chats tab; Cloudora (full) has Drive + Chats.
7. Chat: long-press a received photo/file -> "Save to Drive" -> a file appears in Drive folder "From chat".
8. Chat: long-press your own text message -> Edit -> the edited text shows in the official Telegram app too.
9. Chat header magnifier: search finds messages; tapping a file result opens it.
