# Notifications

What works today (Android):

* A system notification for each new incoming message while the app is in the background and the
  process is alive (lib/features/chat/message_notifier.dart, scripts/android/MainActivity.kt).
  Muted chats, your own messages, chats hidden by parental control and old history never notify.
  Settings > Notifications has the switches (on/off, show text).
* "Stay connected in the background" (Android, on by default): this is also what official Telegram does on phones without Google services.
* "Stay connected in the background" details: a permanent low-priority notification and a
  foreground service keep the process alive, so messages and calls keep arriving on the normal
  Telegram connection. This needs no Google services and no Firebase.

What does not work: when Android stops the process (you swipe it away, or the system kills it
and "Stay connected" is off), nothing arrives until you open the app. Telegram's own push needs
Firebase Cloud Messaging; see the owner steps given in the chat that delivered this file. Windows
shows a toast for new messages and incoming calls while Cloudora runs (also minimised to the tray),
the same model as Telegram Desktop, which has no push either.
