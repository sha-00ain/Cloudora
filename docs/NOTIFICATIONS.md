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

## Why a Firebase project of your own does not give push

Telegram's API docs say the GCM/FCM application key must be set in Telegram's own application settings for the api_id, so only Telegram's servers can push to FCM tokens that belong to *their* Firebase project. A token from your Firebase project cannot be used by Telegram. The only third-party route is Web Push (token type 10): Telegram posts an encrypted message to an HTTPS endpoint you control; a small relay (for example a Cloud Function using your service account) would forward it to the phone through FCM, and the app would decrypt it in a background service. That needs native Android code (FirebaseMessagingService, Gradle changes), a relay with billing enabled and RFC 8291 decryption, none of which can be checked here without building, so it is not included. The "Stay connected" service is the supported way for now.
