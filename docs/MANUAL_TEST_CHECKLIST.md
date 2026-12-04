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

## Phase 14 - identity, home, navigation, login
1. Install both apps. Cloudora Drive is teal with a cloud mark; **Cloudora is indigo with a chat-cloud mark** and its welcome screen has **Log in** and **Sign up** (Drive has "Connect Telegram").
2. Phone step: "Log in with QR code" shows a QR. Scan it from Telegram on another device (Settings -> Devices -> Link Desktop Device): you are logged in without typing a code. "Use phone number instead" goes back.
3. Sign-up (use a spare number only if you have one): Sign up -> number -> code -> name screen -> account is created. (If this cannot be tested, say so.)
4. If Telegram asks for an e-mail: address, then the e-mailed code works.
5. Drive tab opens first (Drive app) / Chats first (Cloudora). Cloudora tabs: Chats, Contacts, Drive, Profile, Settings; Drive app tabs: Drive, Profile, Settings.
6. Drive home: recent-file previews in a row on top; below, category cards, all the same size on phone and on the Windows window (only the number per row changes). Tapping a preview opens the file.
7. Contacts: your contacts load, search works, tapping one opens the chat and a message can be sent.
8. Profile shows your photo (if you have one), name, @username, number, connection state; Sign out works.
9. Settings: True black makes dark mode pure black; text size slider changes text everywhere (and survives restart); Auto backup opens the backup screen.
10. Bangla: new labels read naturally (report any that do not).

## Phases 15 and 16 - sizes, privacy, accounts, Gallery
1. Android: buttons are tall (touch size). Windows: buttons and list rows are visibly more compact; Drive category cards are a fixed size on each platform.
2. Settings -> Privacy and security: values load; change "Last seen and online" to My contacts, then open the official Telegram app: the same value shows there. Setting a value Telegram refuses shows an error and the old value returns. Per-user exceptions you set in Telegram are still there afterwards.
3. Profile -> Add account: the welcome screen has "Back to my account". Sign in a second account; Profile now lists both; tap the first one: after a few seconds it is back with its own files and chats. Restart the app: the last selected account opens.
4. Sign out of the second account: the app continues in the first one and the second is gone from the list.
5. Updating over an existing install keeps your first account signed in (no new login).
6. Drive app: tabs are Gallery, Drive, Profile; Profile has a Settings entry.
7. Gallery (Android): allow photo access; photos appear by day. Pull down to refresh. Long-press a photo, Back up: a snackbar says how many were queued, the cloud tick appears, and the file is in Drive -> Backups -> <folder>.
8. Gallery: auto backup switch on -> take a photo, wait; it uploads. Off -> stops.
9. Gallery: filters, search by name/month, Albums view, favorite heart, "On this day" (only if you have older photos from today's date), viewer swipe/zoom/video.
10. Delete a backed-up photo from the phone, refresh: it moves to "Only in the cloud" and still opens.
11. Windows: Gallery shows the Pictures and Videos folders.

## Phases 17 and 18 - Profile, Settings, security, folders, Drive tools
1. Profile looks like Telegram's (avatar, name, status, Set photo / Edit info / Settings, card with phone, bio, username). Edit info: change name, bio, username; the official app shows the same. A taken username shows an error and keeps the old one. Set photo: pick an image; it appears here and in Telegram.
2. Cloudora tabs: Chats, Contacts, Drive, Settings, Profile. Drive app: Gallery, Drive, Profile.
3. Settings: every row opens a page and back works; language switch English <-> Bangla applies at once.
4. Privacy and security: all rows load and save; Devices lists this device as current, ending another session removes it (check in Telegram); Blocked users unblock works.
5. Two-step verification: set a password with a hint, sign out and in again, the password is asked; change it; remove it. Do not write the real password anywhere.
6. App passcode: turn on, close and reopen the app (asks the code); wrong code five times locks for 30 s; auto-lock timeout works; turn off needs the current code.
7. Second account: the key fix - sign in two accounts, sign out of one; the other still opens without a new login.
8. Chat folders: folders from the official app show as chips; selecting one lists only its chats; a new folder made in Telegram appears without restart; the Cloudora storage chat is never listed.
9. Duplicates: upload the same file twice (or copy in Telegram and refresh); More -> Duplicate finder lists it; "Move extras to trash" asks first; the oldest stays; the files are in Trash and still on Telegram until deleted there.
10. Rename files: select 3 files -> menu -> Rename files: preview updates while typing; a clash shows "Name already used" and Apply is disabled; numbering renames all; the names in Drive and in the Telegram captions match.
11. Storage analytics: totals match the Drive home; by-type and largest lists look right; trash line appears when the trash is not empty.

## Phases 19 and 20 - transfer queue, music, chat actions, scheduled messages
1. Upload 3 files, switch the network off: the transfers sheet shows "n running / n waiting / n failed" and **Retry failed**; switch the network on, tap it: they run again. **Cancel all** stops everything; cancelled ones are not retried by "Retry failed".
2. Drive -> More -> Music player (with at least 2 audio files): the first track plays; Next / Previous change track; shuffle plays every track once; repeat one repeats at the end of a track, repeat all wraps; letting a track end moves to the next. Leaving the page stops playback and the cache copy is released. With no audio files a message says so.
3. Chats: long-press a chat -> Pin: it moves to the top and the official app agrees; Unpin. Mute for 1 hour: the muted icon shows and the unread badge turns grey; Unmute. Pin more chats than Telegram allows: a clear message appears and nothing breaks.
4. Check in the official app that muting here did not reset the chat's sound or preview settings.
5. Scheduled messages: type text, tap the clock, pick a time two minutes ahead: "Scheduled for ..." appears. Close the app completely; at that time the message arrives (check the other device). The header "scheduled" button lists pending messages; delete one and confirm it is gone in the official app too.
6. A time less than a minute ahead or past is refused with a message; channels (read-only) show no clock button.


## Phases 21 to 23 - import, integrity, notes, vault, protection, URL upload, rules
1. Import: Drive -> More -> Import -> Add; pick a channel that has documents. After the scan `Imported/<name>` holds them; they open and download. Add a document in that chat, pull to refresh: it appears. Remove the source: the rows go, the chat is untouched. The Cloudora storage chat is not offered.
2. Delete forever on an imported file does nothing on Telegram (check the chat). On a normal Drive file it deletes the message as before.
3. Integrity: delete one Drive file's message in the official app, More -> Integrity -> Check now: it is listed as missing; "Remove from list" removes only the local row.
4. Notes: select one file -> Note; text is kept after restart; an empty note removes it.
5. Vault: More -> Add to encrypted vault, pick a file, password twice (a mismatch blocks Continue). A `.cvault` file uploads; the original is unchanged. Select it -> Decrypt a copy: wrong password gives "Wrong password..." and no file; the right one saves the original in the download folder; a second decrypt does not overwrite (`name (1)`). Test one file over 5 MB. On a second device with the same password it also opens.
6. Passcode page: Lock now locks at once. Set a decoy passcode (it cannot equal the passcode). Lock, open with the decoy: hidden chats are not shown, the eye button and decoy settings are absent. Open with the real passcode: everything is back.
7. Chats: long-press a chat -> Hide chat; it leaves the list and the unread badge. Eye button -> passcode -> it shows; Lock now hides it again. Unhide from the long-press menu.
8. Upload from a link: a public PDF link uploads under its own name; a 404 link, a `ftp://` link and a text that is not a link show clear messages.
9. Transfers sheet: Pause queue with 3 queued uploads: running ones finish, no new one starts; Resume starts them. Set "At a time" to 1 and 4; the choice is still there after restart.
10. Folder rules: add `pdf` -> `Documents/PDF`, press Apply: top-level PDFs move, files already in folders stay. Rules survive a restart.

## Phases 24 and 25 - chat completion, ZIP, accent
1. Message menu: tap a quick reaction; the chip appears with a count; tapping it again removes it; choosing another emoji replaces yours. In a channel you cannot post in, the reaction row is absent.
2. Forward a message to another chat; check the chat in the official app. Pin a message (in a chat where you may): the pin mark shows; unpin works. In a chat where pinning is not allowed a message says Telegram did not allow it.
3. Long-press a chat -> Archive: it leaves the list; the archive button above the list opens it; the restore button moves it back. Mark as unread shows a dot; Mark as read removes it.
4. Chat menu (three dots): Auto-delete -> 1 day (check in the official app); Clear history for me; in a private chat Clear for everyone. Export chat -> text and HTML: open both files and compare with the chat; a chat with more than 5000 messages says it was cut.
5. Type text in a chat, leave without sending: the list shows "Draft:"; the draft appears in the official app. Send it: the draft goes.
6. Search in a chat: tap Photos / Links with an empty query; results match. Send yourself `https://bit.ly/x`, `http://1.2.3.4/` and a file named `setup.exe`: each shows a warning.
7. Privacy and security -> Proxy: add a proxy you control; it shows "In use"; switch off; remove. A wrong server shows no crash.
8. Drive: More -> Compress files to ZIP: pick two files; a `.zip` uploads. Select a ZIP in Drive -> Extract ZIP: a folder with the files appears in the download folder. A ZIP with `../` entries (made by hand) extracts nothing and says so.
9. Appearance: pick each accent colour; the app recolours in light, dark and true black; Default restores the edition colour; it survives a restart.

## Phases 26 to 31 - chat extras, groups, bots, secret chats, screenshot block
1. Long-press a message with text -> Translate: a dialog shows the translation in the app language. If Telegram refuses (limits), a clear message appears.
2. Long-press a message -> Save to Saved Messages: it appears in Saved Messages in the official app.
3. Type text, three dots -> Repeating scheduled message: pick a date and time, Every day, 3 times. The scheduled list shows three entries on three days at the same clock time; delete one; the official app agrees.
4. Three dots -> Poll: needs a question and two options. Send an anonymous poll, then one with several answers; check both in the official app. In a channel you cannot post in, the entry is absent.
5. Three dots -> Contact card: send a name and number; the chat shows "👤 name / number". Received polls, locations and venues show as text.
6. Privacy and security -> Notifications by chat type: switch Groups off; a new group message is silent; the official app shows the same default. A chat you muted by hand stays muted. A failed save puts the switch back.
7. In a group: three dots -> Group info. Members list, search works. As admin: rename, description, slow mode (check in the official app), Create invite link (copied). Long-press a normal member -> Remove from group (they can be re-added) and Ban. Owners and admins have no menu. As a plain member none of the admin tools show. Leave asks first and closes the chat.
8. In a channel you do not own: Group info shows a note that the member list is for admins only; Leave works.
9. Open a chat with a bot (for example @BotFather): the terminal button lists its commands; picking one fills the message box with `/command `.
10. Contacts: long-press a contact -> Start secret chat. The chat shows a lock; forward, reactions, pin and the clock button are missing. Open the official app on the same phone: the secret chat exists. It is not on other devices (Telegram rule).
11. Android: Privacy and security -> Hide app in screenshots: take a screenshot (blocked or black), open the recent-apps screen (blank preview). Switch off: both work. After a restart the choice is kept and active. On Windows the switch is not shown.
12. Poll creation shows the poll as a poll in the official app. If it fails with an error about the question format, tell the developer: this is the TDLib 1.8.69 shape that could not be checked without a device.

## Second round - report, Wi-Fi only, voice, fingerprint, admin, location, read aloud
1. Chat menu -> Report chat: Telegram's options appear; pick one; if asked, type details; "Thank you..." appears. Long-press a received message -> Report message: same, for that message. Own messages have no Report. Stop half-way: nothing is sent.
2. Transfers sheet -> Wi-Fi only on, switch Wi-Fi off (mobile data): a new upload stays queued ("Waiting for Wi-Fi"); Wi-Fi on: it starts; off again while one runs: the running one finishes. The choice survives a restart. On a phone that cannot tell, the chip is absent.
3. Android: record a voice message (microphone button): first time the permission prompt appears; stop sends it; the official app plays it. Cancel (bin) sends nothing; a 0-second tap says too short. If sending fails with a format error, tell the developer (Ogg Opus support differs by phone, Android 10+ expected).
4. Android: Passcode page -> Unlock with fingerprint: the system prompt appears; wrong finger keeps it off. Lock now: the prompt shows on the lock screen; success opens the app; the button and the passcode still work. With a decoy set, the fingerprint opens the real mode. After 5 wrong passcodes the fingerprint is refused until the wait ends. If the prompt never appears, tell the developer (AppCompat theme patch).
5. In a group where you are owner/admin with promote right: long-press a member -> Make admin; the role label changes; check in the official app. Long-press an admin -> Remove admin rights. Owners have no menu.
6. Three dots -> Location: wrong numbers (95 latitude) keep Send disabled; valid numbers send a map pin that the official app shows.
7. Long-press a text message -> Read aloud: the phone speaks in the app language; with no voice installed a hint appears.
8. A call made from the official app shows in the chat as "Call (ended, 2:05)" / "(missed)".

9. Export a chat -> PDF: open the file; Bangla text must look correct (joined letters).
10. Chats -> Folders: create, rename, pick chats, delete; check in the official app. Chat action -> Folder adds/removes.
11. Group info -> Member permissions (admin): toggle, save, check in the official app.
12. Privacy and security -> Data controls: Low-data on/off (official app's auto-download changes); Clear imported contacts.
13. More -> Stickers: send a sticker and a GIF; the official app shows them.
14. More -> Location: "Here" asks permission and sends a pin; Live 15 min updates while the app is open and Stop (top bar) ends it.
15. Private chat -> More -> Disappearing photo: the receiver sees a timer photo. Not offered in secret chats.
16. Person chat -> More -> Call in Telegram: official app opens that profile.
17. Install both editions: launcher icons differ (teal Drive, blue full).
18. (Only for a build made with `with_calls`.) Chat menu -> Voice call between two phones: ring, answer, hear both ways, mute, speaker, background (notification shown), hang up from each side, emoji identical on both screens.
19. Missed / declined call: the caller sees the right label. Microphone refused: a notice, no call.
