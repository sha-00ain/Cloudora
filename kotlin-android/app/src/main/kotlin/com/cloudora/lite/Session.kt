package com.cloudora.lite

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.SecureRandom

sealed class AuthState {
    object Starting : AuthState()
    object WaitPhone : AuthState()
    class WaitCode(val phone: String) : AuthState()
    class WaitPassword(val hint: String) : AuthState()
    object Ready : AuthState()
    object NoAccount : AuthState()
    object Unsupported : AuthState()
    object Closed : AuthState()
}

interface SessionListener {
    fun onAuth(state: AuthState)
    fun onChats()
    fun onMessages()
    fun onError(messageRes: Int)
    fun onNotify(title: String, body: String)
    fun onOpenPath(path: String)
}

class ChatDetails(var description: String = "", var username: String = "", var phone: String = "")

/** Owns the TDLib client. All callbacks and all [Store] access happen on the main thread. */
class Session(private val ctx: Context, var listener: SessionListener) {
    private val main = Handler(Looper.getMainLooper())
    val store = Store()
    val details = HashMap<Long, ChatDetails>()
    var auth: AuthState = AuthState.Starting
        private set

    private var dirty = 0
    private val flush = Runnable {
        val d = dirty
        dirty = 0
        if (d and Change.CHATS != 0) listener.onChats()
        if (d and Change.MESSAGES != 0) listener.onMessages()
    }

    private val client = TdClient { u -> main.post { handle(u) } }

    private fun handle(u: JSONObject) {
        if (u.kind() == "updateAuthorizationState") {
            onAuthState(u.obj("authorization_state"))
            return
        }
        store.noticeFor(u)?.let { listener.onNotify(it.first, it.second) }
        val change = store.apply(u)
        for (p in store.takeReadyToOpen()) listener.onOpenPath(p)
        for (id in store.pendingDownloads()) download(id, 1)
        if (change != Change.NONE) {
            dirty = dirty or change
            // Coalesce bursts of updates into one redraw.
            main.removeCallbacks(flush)
            main.postDelayed(flush, 40)
        }
    }

    private fun onAuthState(s: JSONObject) {
        auth = when (s.kind()) {
            "authorizationStateWaitTdlibParameters" -> {
                client.send(parameters())
                AuthState.Starting
            }
            "authorizationStateWaitPhoneNumber" -> AuthState.WaitPhone
            "authorizationStateWaitCode" -> AuthState.WaitCode(s.obj("code_info").str("phone_number"))
            "authorizationStateWaitPassword" -> AuthState.WaitPassword(s.str("password_hint"))
            "authorizationStateWaitRegistration" -> AuthState.NoAccount
            "authorizationStateReady" -> {
                client.send(req("getMe")) { r -> Extras.labelAccount(Prefs(ctx), "${r.str("first_name")} ${r.str("last_name")}".trim()) }
                client.send(req("loadChats", "chat_list" to req("chatListMain"), "limit" to 100)) {}
                client.send(req("loadActiveStories", "story_list" to req("storyListMain"))) {}
                AuthState.Ready
            }
            "authorizationStateLoggingOut", "authorizationStateClosing", "authorizationStateClosed" -> AuthState.Closed
            else -> AuthState.Unsupported
        }
        listener.onAuth(auth)
    }

    private fun parameters(): JSONObject {
        val acc = Prefs(ctx).account
        val sfx = if (acc == 0) "" else "-$acc"
        val dir = File(ctx.filesDir, "tdlib$sfx").apply { mkdirs() }
        return req(
            "setTdlibParameters",
            "use_test_dc" to false,
            "database_directory" to dir.absolutePath,
            "files_directory" to File(ctx.filesDir, "files$sfx").absolutePath,
            "database_encryption_key" to databaseKey(),
            "use_file_database" to false,
            "use_chat_info_database" to true,
            "use_message_database" to false,
            "use_secret_chats" to true,
            "api_id" to Creds.id(),
            "api_hash" to Creds.hash(),
            "system_language_code" to java.util.Locale.getDefault().language,
            "device_model" to android.os.Build.MODEL,
            "system_version" to "Android ${android.os.Build.VERSION.RELEASE}",
            "application_version" to BuildConfig.VERSION_NAME,
        )
    }

    /** Random 256-bit key kept in the app's private storage (protected by the Android sandbox). */
    private fun databaseKey(): String {
        val acc = Prefs(ctx).account
        val f = File(ctx.filesDir, if (acc == 0) "db.key" else "db$acc.key")
        if (f.exists()) f.readText().trim().takeIf { it.isNotEmpty() }?.let { return it }
        val bytes = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val key = Base64.encodeToString(bytes, Base64.NO_WRAP)
        f.writeText(key)
        return key
    }

    private fun run(request: JSONObject, then: (() -> Unit)? = null) {
        client.send(request) { r ->
            main.post {
                if (r.kind() == "error") listener.onError(errorRes(r.optInt("code", 0), r.str("message"))) else then?.invoke()
            }
        }
    }

    private fun errorRes(code: Int, message: String): Int = when {
        message.startsWith("PHONE_NUMBER_INVALID") -> R.string.err_phone
        message.startsWith("PHONE_CODE_INVALID") -> R.string.err_code
        message.startsWith("PHONE_CODE_EXPIRED") -> R.string.err_expired
        message.startsWith("PASSWORD_HASH_INVALID") -> R.string.err_password
        message.startsWith("FLOOD_WAIT") || code == 429 -> R.string.err_flood
        else -> R.string.err_generic
    }

    fun submitPhone(p: String) = run(req("setAuthenticationPhoneNumber", "phone_number" to p.trim()))
    fun submitCode(c: String) = run(req("checkAuthenticationCode", "code" to c.trim()))
    fun submitPassword(p: String) = run(req("checkAuthenticationPassword", "password" to p))
    fun logOut() = run(req("logOut"))

    private fun download(fileId: Int, priority: Int) {
        client.send(
            req(
                "downloadFile",
                "file_id" to fileId, "priority" to priority, "offset" to 0, "limit" to 0, "synchronous" to false,
            ),
        )
    }

    fun openChat(id: Long) {
        store.setOpen(id)
        listener.onMessages()
        client.send(req("openChat", "chat_id" to id))
        loadHistory(id, 2)
        loadPinned(id)
        fetchDetails(id)
    }

    private fun loadHistory(id: Long, attempts: Int) {
        client.send(
            req(
                "getChatHistory",
                "chat_id" to id, "from_message_id" to 0, "offset" to 0, "limit" to 40, "only_local" to false,
            ),
        ) { r ->
            main.post {
                if (r.kind() == "error") {
                    listener.onError(R.string.err_generic)
                    return@post
                }
                store.setHistory(id, r)
                for (f in store.pendingDownloads()) download(f, 1)
                listener.onMessages()
                // TDLib may answer with few messages while it syncs; ask once more.
                if ((r.optJSONArray("messages")?.length() ?: 0) < 2 && attempts > 1) loadHistory(id, attempts - 1)
            }
        }
    }

    private fun fetchDetails(chatId: Long) {
        val chat = store.chat(chatId) ?: return
        val d = details.getOrPut(chatId) { ChatDetails() }
        fun uname(o: JSONObject): String = o.obj("usernames").str("editable_username").let { if (it.isEmpty()) "" else "@$it" }
        when (chat.kind) {
            ChatKind.PRIVATE -> {
                client.send(req("getUser", "user_id" to chat.userId)) { u ->
                    main.post {
                        d.username = uname(u)
                        d.phone = u.str("phone_number")
                        store.apply(JSONObject().put("@type", "updateUser").put("user", u))
                        listener.onMessages()
                    }
                }
                client.send(req("getUserFullInfo", "user_id" to chat.userId)) { f ->
                    // bio is a plain string in older TDLib and formattedText in newer.
                    val bio = f.opt("bio")
                    main.post { d.description = if (bio is JSONObject) bio.str("text") else (bio as? String ?: "") }
                }
            }
            else -> {
                // Group/channel ids are encoded in the chat id; ask TDLib via getChat.
                client.send(req("getChat", "chat_id" to chatId)) { c ->
                    val t = c.obj("type")
                    when (t.kind()) {
                        "chatTypeBasicGroup" -> client.send(req("getBasicGroup", "basic_group_id" to t.optLong("basic_group_id"))) { g ->
                            main.post {
                                store.setMemberCount(chatId, g.optInt("member_count", 0))
                                listener.onMessages()
                            }
                        }
                        "chatTypeSupergroup" -> {
                            val sid = t.optLong("supergroup_id")
                            client.send(req("getSupergroup", "supergroup_id" to sid)) { g ->
                                main.post {
                                    store.setMemberCount(chatId, g.optInt("member_count", 0))
                                    d.username = uname(g)
                                    listener.onMessages()
                                }
                            }
                            client.send(req("getSupergroupFullInfo", "supergroup_id" to sid)) { f ->
                                main.post { d.description = f.str("description") }
                            }
                        }
                    }
                }
            }
        }
    }

    fun closeChat() {
        store.open?.let { client.send(req("closeChat", "chat_id" to it)) }
        store.setOpen(null)
        listener.onMessages()
    }

    private fun input(text: String): JSONObject = req("formattedText", "text" to text)

    private fun sendContent(chatId: Long, content: JSONObject) =
        run(req("sendMessage", "chat_id" to chatId, "input_message_content" to content))

    fun sendText(chatId: Long, text: String) {
        val t = text.trim()
        if (t.isEmpty()) return
        sendContent(chatId, req("inputMessageText", "text" to input(t)))
    }

    fun sendReply(chatId: Long, text: String, replyTo: Long) {
        val t = text.trim()
        if (t.isEmpty()) return
        val r = req("sendMessage", "chat_id" to chatId, "input_message_content" to req("inputMessageText", "text" to input(t)))
        if (replyTo != 0L) r.put("reply_to", req("inputMessageReplyToMessage", "message_id" to replyTo))
        run(r)
    }

    fun editText(chatId: Long, messageId: Long, text: String) {
        val t = text.trim()
        if (t.isEmpty()) return
        run(req("editMessageText", "chat_id" to chatId, "message_id" to messageId,
            "input_message_content" to req("inputMessageText", "text" to input(t))))
    }

    fun deleteMessage(chatId: Long, id: Long, revoke: Boolean) =
        run(req("deleteMessages", "chat_id" to chatId, "message_ids" to org.json.JSONArray().put(id), "revoke" to revoke))

    fun deleteMessages(chatId: Long, ids: Collection<Long>, revoke: Boolean) =
        run(req("deleteMessages", "chat_id" to chatId, "message_ids" to org.json.JSONArray(ids.toList()), "revoke" to revoke))

    fun forwardMany(toChat: Long, fromChat: Long, ids: Collection<Long>, copy: Boolean) = run(
        req("forwardMessages", "chat_id" to toChat, "from_chat_id" to fromChat,
            "message_ids" to org.json.JSONArray(ids.sorted()), "send_copy" to copy, "remove_caption" to false),
    )

    fun adminMembers(chatId: Long, done: (List<Pair<Long, String>>) -> Unit) {
        val c = store.chats[chatId] ?: return
        val request = when {
            c.kind == ChatKind.PRIVATE || c.typeId == 0L -> return
            c.isSuper -> req("getSupergroupMembers", "supergroup_id" to c.typeId, "filter" to req("supergroupMembersFilterRecent"), "offset" to 0, "limit" to 50)
            else -> req("getBasicGroupFullInfo", "basic_group_id" to c.typeId)
        }
        client.send(request) { r ->
            val out = ArrayList<Pair<Long, String>>()
            val arr = r.optJSONArray("members")
            if (arr != null) for (i in 0 until arr.length()) {
                val uid = arr.optJSONObject(i)?.obj("member_id")?.optLong("user_id", 0L) ?: continue
                out.add(uid to store.userName(uid).ifEmpty { uid.toString() })
            }
            main.post { done(out) }
        }
    }

    fun banMember(chatId: Long, userId: Long) = run(
        req("setChatMemberStatus", "chat_id" to chatId, "member_id" to req("messageSenderUser", "user_id" to userId),
            "status" to req("chatMemberStatusBanned", "banned_until_date" to 0)),
    )

    fun setProfilePhoto(path: String) = run(
        req("setProfilePhoto", "photo" to req("inputChatPhotoStatic", "photo" to req("inputFileLocal", "path" to path)), "is_public" to false),
    )

    fun sendAlbum(chatId: Long, paths: List<String>) {
        if (paths.size < 2) { paths.firstOrNull()?.let { sendPhoto(chatId, it) }; return }
        val arr = org.json.JSONArray()
        paths.take(10).forEach { arr.put(req("inputMessagePhoto", "photo" to req("inputFileLocal", "path" to it))) }
        run(req("sendMessageAlbum", "chat_id" to chatId, "input_message_contents" to arr))
    }

    fun forward(toChat: Long, fromChat: Long, id: Long) = run(
        req("forwardMessages", "chat_id" to toChat, "from_chat_id" to fromChat,
            "message_ids" to org.json.JSONArray().put(id), "send_copy" to false, "remove_caption" to false),
    )

    fun react(chatId: Long, id: Long, emoji: String, add: Boolean) {
        val type = req("reactionTypeEmoji", "emoji" to emoji)
        run(
            if (add) req("addMessageReaction", "chat_id" to chatId, "message_id" to id, "reaction_type" to type,
                "is_big" to false, "update_recent_reactions" to true)
            else req("removeMessageReaction", "chat_id" to chatId, "message_id" to id, "reaction_type" to type),
        )
    }

    fun setPinned(chatId: Long, pinned: Boolean) =
        run(req("toggleChatIsPinned", "chat_list" to req("chatListMain"), "chat_id" to chatId, "is_pinned" to pinned))

    fun setMuted(chatId: Long, muted: Boolean) = run(
        req("setChatNotificationSettings", "chat_id" to chatId, "notification_settings" to req(
            "chatNotificationSettings",
            "use_default_mute_for" to false, "mute_for" to (if (muted) 366 * 24 * 3600 else 0),
            "use_default_sound" to true, "use_default_show_preview" to true, "use_default_mute_stories" to true,
            "use_default_story_sound" to true, "use_default_show_story_poster" to true,
            "use_default_disable_pinned_message_notifications" to true,
            "use_default_disable_mention_notifications" to true,
        )),
    )

    fun setArchived(chatId: Long, archived: Boolean) = run(
        req("addChatToList", "chat_id" to chatId, "chat_list" to req(if (archived) "chatListArchive" else "chatListMain")),
    )

    fun markUnread(chatId: Long) =
        run(req("toggleChatIsMarkedAsUnread", "chat_id" to chatId, "is_marked_as_unread" to true))

    /** The archive list is not loaded by default. */
    fun loadArchive() = run(req("loadChats", "chat_list" to req("chatListArchive"), "limit" to 100))

    fun loadOlder() {
        val chat = store.open ?: return
        val from = store.oldestId()
        if (from == 0L) return
        client.send(
            req("getChatHistory", "chat_id" to chat, "from_message_id" to from, "offset" to 0, "limit" to 40, "only_local" to false),
        ) { r ->
            main.post {
                if (r.kind() != "error" && store.setHistoryOlder(chat, r) > 0) {
                    for (f in store.pendingDownloads()) download(f, 1)
                    listener.onMessages()
                }
            }
        }
    }

    /** Saved contacts as (user id, name), sorted by name; delivered on the main thread. */
    fun loadContacts(done: (List<Pair<Long, String>>) -> Unit) {
        client.send(req("getContacts")) { r ->
            main.post {
                val ids = r.optJSONArray("user_ids")
                if (ids == null) {
                    done(emptyList())
                    return@post
                }
                val out = ArrayList<Pair<Long, String>>()
                val n = minOf(ids.length(), 200)
                var left = n
                if (left == 0) done(out)
                for (i in 0 until n) {
                    val uid = ids.optLong(i)
                    client.send(req("getUser", "user_id" to uid)) { u ->
                        main.post {
                            val name = "${u.str("first_name")} ${u.str("last_name")}".trim()
                            if (name.isNotEmpty()) out.add(uid to name)
                            if (--left == 0) done(out.sortedBy { it.second.lowercase() })
                        }
                    }
                }
            }
        }
    }

    fun startChat(userId: Long, done: (Long) -> Unit) {
        client.send(req("createPrivateChat", "user_id" to userId, "force" to false)) { c ->
            main.post { val id = c.optLong("id", 0L); if (id != 0L) done(id) }
        }
    }

    fun startSecretChat(userId: Long, done: (Long) -> Unit) {
        client.send(req("createNewSecretChat", "user_id" to userId)) { c ->
            main.post { val id = c.optLong("id", 0L); if (id != 0L) done(id) }
        }
    }

    /** Sends a recorded voice note (OGG/Opus file). [waveform] may be empty. */
    fun sendVoice(chatId: Long, path: String, seconds: Int) = sendContent(
        chatId,
        req(
            "inputMessageVoiceNote",
            "voice_note" to req("inputFileLocal", "path" to path),
            "duration" to seconds,
            "waveform" to "",
            "caption" to input(""),
        ),
    )

    private fun loadPinned(chatId: Long) {
        client.send(req("getChatPinnedMessage", "chat_id" to chatId)) { r ->
            main.post {
                if (store.open != chatId) return@post
                store.pinned = if (r.kind() == "message") parseMessage(r).let { it.id to store.preview(it) } else null
                listener.onMessages()
            }
        }
    }

    /** Result of a request that answers with one text: translation, invite link, member list. */
    private fun ask(request: JSONObject, done: (JSONObject) -> String) {
        client.send(request) { r ->
            main.post {
                if (r.kind() == "error") listener.onError(R.string.err_generic) else infoHandler?.invoke(done(r))
            }
        }
    }

    /** Set by the screen that wants to show Info texts (dialog). */
    var infoHandler: ((String) -> Unit)? = null

    fun translate(chatId: Long, id: Long, lang: String) =
        ask(req("translateMessageText", "chat_id" to chatId, "message_id" to id, "to_language_code" to lang)) { it.str("text") }

    fun inviteLink(chatId: Long) = ask(
        req("createChatInviteLink", "chat_id" to chatId, "name" to "", "expiration_date" to 0, "member_limit" to 0, "creates_join_request" to false),
    ) { it.str("invite_link") }

    fun members(chatId: Long) {
        val c = store.chats[chatId] ?: return
        val request = when {
            c.kind == ChatKind.PRIVATE || c.typeId == 0L -> return
            c.isSuper -> req("getSupergroupMembers", "supergroup_id" to c.typeId, "filter" to req("supergroupMembersFilterRecent"), "offset" to 0, "limit" to 50)
            else -> req("getBasicGroupFullInfo", "basic_group_id" to c.typeId)
        }
        ask(request) { r ->
            val arr = r.optJSONArray("members")
            val names = ArrayList<String>()
            if (arr != null) for (i in 0 until arr.length()) {
                val uid = arr.optJSONObject(i)?.obj("member_id")?.optLong("user_id", 0L) ?: continue
                names.add(store.userName(uid).ifEmpty { uid.toString() })
            }
            names.joinToString("\n")
        }
    }

    fun sendAt(chatId: Long, text: String, whenSec: Long) {
        val t = text.trim()
        if (t.isEmpty()) return
        run(
            req(
                "sendMessage", "chat_id" to chatId,
                "options" to req("messageSendOptions", "scheduling_state" to req("messageSchedulingStateSendAtDate", "send_date" to whenSec)),
                "input_message_content" to req("inputMessageText", "text" to input(t)),
            ),
        )
    }

    fun remindMe(text: String, whenSec: Long) {
        client.send(req("getMe")) { me -> main.post { val id = me.optLong("id", 0L); if (id != 0L) sendAt(id, text, whenSec) } }
    }

    fun setName(first: String, last: String) = run(req("setName", "first_name" to first.trim(), "last_name" to last.trim()))
    fun setBio(bio: String) = run(req("setBio", "bio" to bio.trim()))
    fun setUsername(u: String) = run(req("setUsername", "username" to u.trim().trimStart('@')))
    fun addContact(phone: String, first: String, last: String) = run(
        req("addContact", "contact" to req("contact", "phone_number" to phone.trim(), "first_name" to first.trim(), "last_name" to last.trim(), "user_id" to 0), "share_phone_number" to false),
    )
    /** Fetches the next unseen story of [chatId], downloads it and marks it seen. */
    fun openStory(chatId: Long, done: (StoryData?) -> Unit) {
        val sc = store.stories.firstOrNull { it.chatId == chatId } ?: return
        val id = sc.nextId() ?: return
        val title = store.chats[chatId]?.title ?: ""
        Thread {
            var data: StoryData? = null
            try {
                val story = client.call(req("getStory", "story_poster_chat_id" to chatId, "story_id" to id, "only_local" to false))
                val content = story?.obj("content")
                var video = false
                var fileId = 0L
                when (content?.kind()) {
                    "storyContentVideo" -> { video = true; fileId = content.obj("video").obj("video").optLong("id", 0L) }
                    "storyContentPhoto" -> {
                        val sizes = content.obj("photo").optJSONArray("sizes")
                        var bw = -1
                        if (sizes != null) for (i in 0 until sizes.length()) {
                            val s = sizes.optJSONObject(i) ?: continue
                            val w = s.optInt("width", 0)
                            if (w <= 1280 && w > bw) { bw = w; fileId = s.obj("photo").optLong("id", 0L) }
                        }
                    }
                }
                if (fileId != 0L) {
                    val f = client.call(req("downloadFile", "file_id" to fileId, "priority" to 16, "offset" to 0, "limit" to 0, "synchronous" to true), 120000)
                    val path = f?.obj("local")?.optString("path", "") ?: ""
                    client.call(req("openStory", "story_poster_chat_id" to chatId, "story_id" to id))
                    data = StoryData(title, sc.ids.indexOf(id), sc.ids.size, story?.obj("caption")?.optString("text", "") ?: "", video, path)
                }
            } catch (_: Exception) {}
            main.post { done(data) }
        }.start()
    }

    fun markAllRead() = run(req("readChatList", "chat_list" to req("chatListMain")))
    fun setPassword(old: String, new: String) = run(
        req("setPassword", "old_password" to old, "new_password" to new, "new_hint" to "", "set_recovery_email_address" to false),
    )
    fun leaveChat(chatId: Long) = run(req("leaveChat", "chat_id" to chatId))
    fun setAutoDelete(chatId: Long, secs: Int) = run(req("setChatMessageAutoDeleteTime", "chat_id" to chatId, "message_auto_delete_time" to secs))

    fun createGroup(title: String, userId: Long, done: (Long) -> Unit) {
        client.send(req("createNewBasicGroupChat", "title" to title.trim(), "user_ids" to org.json.JSONArray().put(userId))) { r ->
            main.post { val id = if (r.has("chat_id")) r.optLong("chat_id", 0L) else r.optLong("id", 0L); if (id != 0L) done(id) }
        }
    }

    fun searchPublic(query: String, done: (List<Pair<Long, String>>) -> Unit) {
        client.send(req("searchPublicChats", "query" to query.trim())) { r ->
            main.post {
                val ids = r.optJSONArray("chat_ids")
                val out = ArrayList<Pair<Long, String>>()
                if (ids != null) for (i in 0 until ids.length()) store.chats[ids.optLong(i)]?.let { out.add(it.id to it.title) }
                done(out)
            }
        }
    }

    /** Accepts socks5://user:pass@host:port, mtproto://host:port/secret or host:port. */
    fun setProxy(text: String): Boolean {
        val t = text.trim()
        val scheme = if ("://" in t) t.substringBefore("://").lowercase() else "socks5"
        val rest = if ("://" in t) t.substringAfter("://") else t
        fun hp(s: String): Pair<String, Int>? {
            val h = s.substringBeforeLast(':', "")
            val p = s.substringAfterLast(':', "").toIntOrNull() ?: return null
            return if (h.isEmpty() || p !in 1..65535) null else h to p
        }
        val type: JSONObject
        val server: Pair<String, Int>
        when (scheme) {
            "socks5", "socks" -> {
                val auth = if ('@' in rest) rest.substringBeforeLast('@') else ""
                server = hp(rest.substringAfterLast('@')) ?: return false
                type = req("proxyTypeSocks5", "username" to auth.substringBefore(':'), "password" to auth.substringAfter(':', ""))
            }
            "mtproto", "mtproxy" -> {
                val secret = rest.substringAfter('/', "")
                if (secret.isEmpty()) return false
                server = hp(rest.substringBefore('/')) ?: return false
                type = req("proxyTypeMtproto", "secret" to secret)
            }
            else -> return false
        }
        run(req("addProxy", "server" to server.first, "port" to server.second, "enable" to true, "type" to type))
        return true
    }

    fun disableProxy() = run(req("disableProxy"))

    /** Writes the chat as HTML or JSON lines page by page; [done] gets a short result text. */
    fun exportChat(chatId: Long, file: java.io.File, html: Boolean, done: (String) -> Unit) {
        Thread {
            var total = 0
            val msg = try {
                file.bufferedWriter().use { w ->
                    val title = store.chats[chatId]?.title ?: ""
                    if (html) w.write("<!doctype html><meta charset=utf-8><title>${esc(title)}</title><body style=\"font:15px sans-serif;max-width:720px;margin:2em auto\"><h1>${esc(title)}</h1>\n")
                    var from = 0L
                    while (total < 200_000) {
                        val r = client.call(req("getChatHistory", "chat_id" to chatId, "from_message_id" to from, "offset" to 0, "limit" to 100, "only_local" to false)) ?: break
                        val arr = r.optJSONArray("messages") ?: break
                        if (arr.length() == 0) break
                        for (i in 0 until arr.length()) {
                            val m = parseMessage(arr.optJSONObject(i) ?: continue)
                            from = m.id
                            val who = if (m.outgoing) "me" else store.userName(m.sender).ifEmpty { title }
                            if (html) w.write("<p><small>${esc(who)} · ${java.util.Date(m.date * 1000)}</small><br>${esc(m.text).replace("\n", "<br>")}</p>\n")
                            else w.write(JSONObject().put("id", m.id).put("date", m.date).put("from", who).put("text", m.text).toString() + "\n")
                            total++
                        }
                    }
                    if (html) w.write("</body>")
                }
                "$total -> ${file.absolutePath}"
            } catch (e: Exception) {
                "Export failed: ${e.message}"
            }
            main.post { done(msg) }
        }.start()
    }

    private fun esc(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

    fun sendSilent(chatId: Long, text: String, replyTo: Long) {
        val t = text.trim()
        if (t.isEmpty()) return
        val r = req(
            "sendMessage", "chat_id" to chatId,
            "options" to req("messageSendOptions", "disable_notification" to true),
            "input_message_content" to req("inputMessageText", "text" to input(t)),
        )
        if (replyTo != 0L) r.put("reply_to", req("inputMessageReplyToMessage", "message_id" to replyTo))
        run(r)
    }

    fun forwardCopy(toChat: Long, fromChat: Long, id: Long) = run(
        req("forwardMessages", "chat_id" to toChat, "from_chat_id" to fromChat,
            "message_ids" to org.json.JSONArray().put(id), "send_copy" to true, "remove_caption" to false),
    )

    fun loadFolder(id: Long) = run(req("loadChats", "chat_list" to req("chatListFolder", "chat_folder_id" to id), "limit" to 100))

    fun openSaved(done: (Long) -> Unit) {
        client.send(req("getMe")) { me ->
            main.post { val id = me.optLong("id", 0L); if (id != 0L) startChat(id, done) }
        }
    }

    /** Votes in a poll; an empty list retracts the vote. */
    fun votePoll(chatId: Long, messageId: Long, options: List<Int>) = run(
        req(
            "setPollAnswer", "chat_id" to chatId, "message_id" to messageId,
            "option_ids" to org.json.JSONArray().also { a -> options.forEach { a.put(it) } },
        ),
    )

    class SessionInfo(val id: Long, val device: String, val app: String, val current: Boolean, val lastActive: Long)

    fun loadSessions(done: (List<SessionInfo>) -> Unit) {
        client.send(req("getActiveSessions")) { r ->
            main.post {
                val arr = r.optJSONArray("sessions")
                val out = ArrayList<SessionInfo>()
                if (arr != null) for (i in 0 until arr.length()) {
                    val s = arr.optJSONObject(i) ?: continue
                    out.add(
                        SessionInfo(
                            s.optLong("id", 0L), s.str("device_model"),
                            "${s.str("application_name")} ${s.str("application_version")}".trim(),
                            s.optBoolean("is_current", false), s.optLong("last_active_date", 0L),
                        ),
                    )
                }
                out.sortWith(compareByDescending<SessionInfo> { it.current }.thenByDescending { it.lastActive })
                done(out)
            }
        }
    }

    fun endSession(id: Long, then: () -> Unit) = run(req("terminateSession", "session_id" to id), then)
    fun endOtherSessions(then: () -> Unit) = run(req("terminateAllOtherSessions"), then)

    /** (files size, database size) in bytes. */
    fun loadStorage(done: (Long, Long) -> Unit) {
        client.send(req("getStorageStatisticsFast")) { r ->
            main.post { done(r.optLong("files_size", 0L), r.optLong("database_size", 0L)) }
        }
    }

    fun clearCache(then: () -> Unit) = run(
        req(
            "optimizeStorage", "size" to 0, "ttl" to 0, "count" to 0, "immunity_delay" to 0,
            "file_types" to org.json.JSONArray(), "chat_ids" to org.json.JSONArray(),
            "exclude_chat_ids" to org.json.JSONArray(), "return_deleted_file_statistics" to false, "chat_limit" to 0,
        ),
        then,
    )

    companion object {
        /** Last seen, profile photo, calls, forwarded-message link. */
        val PRIVACY = listOf(
            "userPrivacySettingShowStatus", "userPrivacySettingShowProfilePhoto",
            "userPrivacySettingAllowCalls", "userPrivacySettingShowLinkInForwardedMessages",
        )
    }

    /** 0 everybody, 1 contacts, 2 nobody. */
    fun loadPrivacy(which: Int, done: (Int) -> Unit) {
        client.send(req("getUserPrivacySettingRules", "setting" to req(PRIVACY[which]))) { r ->
            main.post {
                val rules = r.optJSONArray("rules")
                var level = 2
                if (rules != null) for (i in 0 until rules.length()) {
                    val k = rules.optJSONObject(i)?.kind() ?: continue
                    if (k == "userPrivacySettingRuleAllowAll") { level = 0; break }
                    if (k == "userPrivacySettingRuleAllowContacts") { level = 1; break }
                    if (k == "userPrivacySettingRuleRestrictAll") { level = 2; break }
                }
                done(level)
            }
        }
    }

    fun setPrivacy(which: Int, level: Int) {
        val rule = listOf("userPrivacySettingRuleAllowAll", "userPrivacySettingRuleAllowContacts", "userPrivacySettingRuleRestrictAll")[level]
        run(
            req(
                "setUserPrivacySettingRules", "setting" to req(PRIVACY[which]),
                "rules" to req("userPrivacySettingRules", "rules" to org.json.JSONArray().put(req(rule))),
            ),
        )
    }

    fun loadBlocked(done: (List<Pair<Long, String>>) -> Unit) {
        client.send(req("getBlockedMessageSenders", "block_list" to req("blockListMain"), "offset" to 0, "limit" to 100)) { r ->
            main.post {
                val arr = r.optJSONArray("senders")
                val ids = ArrayList<Long>()
                if (arr != null) for (i in 0 until arr.length()) {
                    val s = arr.optJSONObject(i) ?: continue
                    if (s.kind() == "messageSenderUser") ids.add(s.optLong("user_id", 0L))
                }
                if (ids.isEmpty()) { done(emptyList()); return@post }
                val out = ArrayList<Pair<Long, String>>()
                var left = ids.size
                for (uid in ids) client.send(req("getUser", "user_id" to uid)) { u ->
                    main.post {
                        out.add(uid to "${u.str("first_name")} ${u.str("last_name")}".trim())
                        if (--left == 0) done(out)
                    }
                }
            }
        }
    }

    fun unblock(userId: Long, then: () -> Unit) = run(
        req("setMessageSenderBlockList", "sender_id" to req("messageSenderUser", "user_id" to userId)),
        then,
    )

    fun sendPhoto(chatId: Long, path: String) = sendContent(
        chatId,
        req("inputMessagePhoto", "photo" to req("inputFileLocal", "path" to path), "caption" to input("")),
    )

    /** "Question | option | *right option" -> poll or quiz. False when the text is not a valid poll. */
    fun sendPoll(chatId: Long, spec: String): Boolean {
        val parts = spec.split('|').map { it.trim() }.filter { it.isNotEmpty() }
        if (parts.size < 3 || parts.size > 11 || parts[0].length > 255) return false
        val opts = parts.drop(1)
        val right = opts.indexOfFirst { it.startsWith("*") }
        val texts = opts.map { it.removePrefix("*").trim() }
        if (texts.any { it.isEmpty() || it.length > 100 }) return false
        val options = org.json.JSONArray()
        for (o in texts) options.put(req("inputPollOption", "text" to input(o)))
        val type = if (right >= 0) req("inputPollTypeQuiz", "correct_option_ids" to org.json.JSONArray().put(right))
        else req("inputPollTypeRegular", "allow_multiple_answers" to false)
        sendContent(
            chatId,
            req("inputMessagePoll", "question" to input(parts[0]), "options" to options, "is_anonymous" to true, "type" to type),
        )
        return true
    }

    fun messageLink(chatId: Long, messageId: Long, then: (String) -> Unit) {
        client.send(req("getMessageLink", "chat_id" to chatId, "message_id" to messageId, "media_timestamp" to 0, "for_album" to false, "in_message_thread" to false)) { r ->
            main.post { if (r.kind() == "error") listener.onError(R.string.err_generic) else then(r.str("link")) }
        }
    }

    fun removeContact(userId: Long) = run(req("removeContacts", "user_ids" to org.json.JSONArray().put(userId)))

    fun sendFile(chatId: Long, path: String) = sendContent(
        chatId,
        req("inputMessageDocument", "document" to req("inputFileLocal", "path" to path), "caption" to input("")),
    )

    fun searchInChat(chatId: Long, query: String) {
        val q = query.trim()
        if (q.isEmpty()) {
            store.search.clear()
            listener.onMessages()
            return
        }
        client.send(
            req("searchChatMessages", "chat_id" to chatId, "query" to q, "from_message_id" to 0, "offset" to 0, "limit" to 50),
        ) { r ->
            main.post {
                store.setSearch(chatId, r)
                listener.onMessages()
            }
        }
    }

    /** Downloads without opening (voice notes, viewer). */
    fun fetch(fileId: Int) = download(fileId, 16)

    fun openMedia(fileId: Int) {
        val ready = store.requestOpen(fileId)
        if (ready != null) listener.onOpenPath(ready) else download(fileId, 32)
    }

    fun markRead(chatId: Long) {
        val ids = JSONArray()
        store.messages.asReversed().filter { !it.outgoing && it.id > 0 }.take(20).forEach { ids.put(it.id) }
        if (ids.length() == 0) return
        client.send(req("viewMessages", "chat_id" to chatId, "message_ids" to ids, "force_read" to true))
    }
}
