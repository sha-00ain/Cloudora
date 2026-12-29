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
                client.send(req("getMe")) {}
                client.send(req("loadChats", "chat_list" to req("chatListMain"), "limit" to 100)) {}
                AuthState.Ready
            }
            "authorizationStateLoggingOut", "authorizationStateClosing", "authorizationStateClosed" -> AuthState.Closed
            else -> AuthState.Unsupported
        }
        listener.onAuth(auth)
    }

    private fun parameters(): JSONObject {
        val dir = File(ctx.filesDir, "tdlib").apply { mkdirs() }
        return req(
            "setTdlibParameters",
            "use_test_dc" to false,
            "database_directory" to dir.absolutePath,
            "files_directory" to File(ctx.filesDir, "files").absolutePath,
            "database_encryption_key" to databaseKey(),
            "use_file_database" to false,
            "use_chat_info_database" to true,
            "use_message_database" to false,
            "use_secret_chats" to false,
            "api_id" to BuildConfig.API_ID,
            "api_hash" to BuildConfig.API_HASH,
            "system_language_code" to java.util.Locale.getDefault().language,
            "device_model" to android.os.Build.MODEL,
            "system_version" to "Android ${android.os.Build.VERSION.RELEASE}",
            "application_version" to BuildConfig.VERSION_NAME,
        )
    }

    /** Random 256-bit key kept in the app's private storage (protected by the Android sandbox). */
    private fun databaseKey(): String {
        val f = File(ctx.filesDir, "db.key")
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

    fun sendPhoto(chatId: Long, path: String) = sendContent(
        chatId,
        req("inputMessagePhoto", "photo" to req("inputFileLocal", "path" to path), "caption" to input("")),
    )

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
