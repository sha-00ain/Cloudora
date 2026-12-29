package com.cloudora.lite

import org.json.JSONArray
import org.json.JSONObject

const val MAX_MESSAGES = 200

object MediaKind {
    const val NONE = 0
    const val PHOTO = 1
    const val VIDEO = 2
    const val FILE = 3
    const val VOICE = 4
    const val STICKER = 5
}

object ChatKind {
    const val OTHER = 0
    const val PRIVATE = 1
    const val GROUP = 2
    const val CHANNEL = 3
}

class Chat(
    val id: Long,
    var title: String = "",
    var lastText: String = "",
    var lastDate: Long = 0,
    var unread: Int = 0,
    var order: Long = 0,
    var pinned: Boolean = false,
    var muted: Boolean = false,
    var kind: Int = ChatKind.OTHER,
    var userId: Long = 0,
    var photoFile: Int = 0,
)

class Msg(
    val id: Long,
    val chatId: Long,
    val sender: Long,
    var text: String,
    val date: Long,
    val outgoing: Boolean,
    val pending: Boolean,
    var mediaKind: Int = MediaKind.NONE,
    var fileId: Int = 0,
    var path: String = "",
    var name: String = "",
    var size: Long = 0,
    var width: Int = 0,
    var height: Int = 0,
    var emoji: String = "",
)

/** Bit set returned by [Store.apply]: what the UI must redraw. */
object Change {
    const val NONE = 0
    const val CHATS = 1
    const val MESSAGES = 2
}

/** Only the chat list and the open chat live in memory (like the Rust client). */
class Store {
    private val chats = HashMap<Long, Chat>()
    private val users = HashMap<Long, String>()
    private val status = HashMap<Long, Pair<Boolean, Long>>()
    private val members = HashMap<Long, Int>()
    private val files = HashMap<Int, String>()
    private val requested = HashSet<Int>()
    private val openWhenReady = HashSet<Int>()
    val readyToOpen = ArrayList<String>()
    var open: Long? = null
        private set
    val messages = ArrayList<Msg>()
    val search = ArrayList<Msg>()

    fun chat(id: Long): Chat? = chats[id]
    fun userName(id: Long): String = users[id] ?: ""
    fun userStatus(id: Long): Pair<Boolean, Long>? = status[id]
    fun memberCount(chatId: Long): Int? = members[chatId]
    fun setMemberCount(chatId: Long, n: Int) {
        members[chatId] = n
    }

    fun mediaPath(m: Msg): String = files[m.fileId] ?: m.path
    fun avatarPath(c: Chat): String = files[c.photoFile] ?: ""

    fun chatList(query: String = ""): List<Chat> {
        val q = query.trim().lowercase()
        return chats.values
            .filter { it.order > 0 && (q.isEmpty() || it.title.lowercase().contains(q)) }
            .sortedWith(compareByDescending<Chat> { it.order }.thenBy { it.id })
    }

    fun setOpen(id: Long?) {
        if (open != id) {
            open = id
            messages.clear()
            search.clear()
        }
    }

    fun setHistory(chatId: Long, reply: JSONObject) {
        if (open != chatId) return
        val arr = reply.optJSONArray("messages") ?: return
        for (i in 0 until arr.length()) {
            val m = arr.optJSONObject(i) ?: continue
            insert(parseMessage(m))
        }
    }

    fun setSearch(chatId: Long, reply: JSONObject) {
        if (open != chatId) return
        search.clear()
        val arr = reply.optJSONArray("messages") ?: return
        for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { search.add(parseMessage(it)) }
        search.reverse()
    }

    private fun insert(m: Msg) {
        if (m.chatId != open) return
        if (m.fileId != 0 && m.path.isNotEmpty()) files[m.fileId] = m.path
        var lo = 0
        var hi = messages.size
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (messages[mid].id < m.id) lo = mid + 1 else hi = mid
        }
        if (lo < messages.size && messages[lo].id == m.id) messages[lo] = m else messages.add(lo, m)
        while (messages.size > MAX_MESSAGES) messages.removeAt(0)
    }

    /** File ids worth downloading now (photos of the open chat, list avatars), each once. */
    fun pendingDownloads(): List<Int> {
        val want = ArrayList<Int>()
        for (m in messages) if (m.mediaKind == MediaKind.PHOTO && m.fileId != 0) want.add(m.fileId)
        chats.values.filter { it.order > 0 && it.photoFile != 0 }
            .sortedByDescending { it.order }.take(60).forEach { want.add(it.photoFile) }
        return want.filter { !files.containsKey(it) && requested.add(it) }
    }

    /** Returns the path if present; otherwise remembers to open when the download finishes. */
    fun requestOpen(fileId: Int): String? {
        files[fileId]?.let { return it }
        openWhenReady.add(fileId)
        requested.add(fileId)
        return null
    }

    fun takeReadyToOpen(): List<String> {
        val out = ArrayList(readyToOpen)
        readyToOpen.clear()
        return out
    }

    /** (title, body) for a local notification, or null. */
    fun noticeFor(u: JSONObject): Pair<String, String>? {
        if (u.kind() != "updateNewMessage") return null
        val m = parseMessage(u.obj("message"))
        if (m.outgoing || m.id <= 0 || m.chatId == open) return null
        val chat = chats[m.chatId] ?: return null
        if (chat.muted || chat.order == 0L) return null
        val what = m.text.ifEmpty { summarize(u.obj("message").obj("content")) }
        val body = if (chat.kind == ChatKind.PRIVATE || userName(m.sender).isEmpty()) what else "${userName(m.sender)}: $what"
        return chat.title to body
    }

    fun apply(u: JSONObject): Int {
        val chatId = u.optLong("chat_id", 0L)
        when (u.kind()) {
            "updateNewChat" -> {
                upsertChat(u.obj("chat"))
                return Change.CHATS
            }
            "updateChatTitle" -> return withChat(chatId) { it.title = u.str("title") }
            "updateChatLastMessage" -> {
                val last = u.obj("last_message")
                val pos = mainPosition(u.optJSONArray("positions"))
                return withChat(chatId) {
                    it.lastText = summarize(last.obj("content"))
                    it.lastDate = last.optLong("date", 0L)
                    it.order = pos?.first ?: 0L
                    it.pinned = pos?.second ?: false
                }
            }
            "updateChatPosition" -> {
                val p = u.obj("position")
                if (p.obj("list").kind() != "chatListMain") return Change.NONE
                return withChat(chatId) {
                    it.order = p.optLong("order", 0L)
                    it.pinned = p.optBoolean("is_pinned", false)
                }
            }
            "updateChatReadInbox" -> return withChat(chatId) { it.unread = u.optInt("unread_count", 0) }
            "updateChatNotificationSettings" ->
                return withChat(chatId) { it.muted = u.obj("notification_settings").optInt("mute_for", 0) > 0 }
            "updateUser" -> {
                val us = u.obj("user")
                val uid = us.optLong("id", 0L)
                users[uid] = "${us.str("first_name")} ${us.str("last_name")}".trim()
                if (us.has("status")) {
                    val st = us.obj("status")
                    status[uid] = (st.kind() == "userStatusOnline") to st.optLong("was_online", 0L)
                }
                return Change.NONE
            }
            "updateUserStatus" -> {
                val st = u.obj("status")
                status[u.optLong("user_id", 0L)] = (st.kind() == "userStatusOnline") to st.optLong("was_online", 0L)
                return Change.MESSAGES
            }
            "updateNewMessage" -> {
                insert(parseMessage(u.obj("message")))
                return Change.MESSAGES
            }
            "updateMessageSendSucceeded" -> {
                val old = u.optLong("old_message_id", 0L)
                messages.removeAll { it.id == old }
                insert(parseMessage(u.obj("message")))
                return Change.MESSAGES
            }
            "updateMessageContent" -> {
                val id = u.optLong("message_id", 0L)
                val content = u.obj("new_content")
                val m = messages.firstOrNull { it.id == id && it.chatId == chatId } ?: return Change.NONE
                m.text = messageText(content)
                val media = parseMedia(content)
                m.mediaKind = media.mediaKind
                m.fileId = media.fileId
                m.name = media.name
                m.size = media.size
                return Change.MESSAGES
            }
            "updateDeleteMessages" -> {
                if (!u.optBoolean("is_permanent", false)) return Change.NONE
                val ids = u.optJSONArray("message_ids") ?: return Change.NONE
                val set = HashSet<Long>()
                for (i in 0 until ids.length()) set.add(ids.optLong(i))
                return if (messages.removeAll { it.chatId == chatId && it.id in set }) Change.MESSAGES else Change.NONE
            }
            "updateFile" -> {
                val f = u.obj("file")
                val path = completedPath(f)
                if (path.isEmpty()) return Change.NONE
                val id = f.optInt("id", 0)
                files[id] = path
                if (openWhenReady.remove(id)) readyToOpen.add(path)
                return Change.CHATS or Change.MESSAGES
            }
        }
        return Change.NONE
    }

    private fun withChat(id: Long, f: (Chat) -> Unit): Int {
        val c = chats[id] ?: return Change.NONE
        f(c)
        return Change.CHATS
    }

    private fun upsertChat(c: JSONObject) {
        val id = c.optLong("id", 0L)
        if (id == 0L) return
        val pos = mainPosition(c.optJSONArray("positions"))
        val last = c.obj("last_message")
        val type = c.obj("type")
        val chat = Chat(id)
        chat.title = c.str("title")
        chat.lastText = summarize(last.obj("content"))
        chat.lastDate = last.optLong("date", 0L)
        chat.unread = c.optInt("unread_count", 0)
        chat.order = pos?.first ?: 0L
        chat.pinned = pos?.second ?: false
        chat.muted = c.obj("notification_settings").optInt("mute_for", 0) > 0
        when (type.kind()) {
            "chatTypePrivate" -> {
                chat.kind = ChatKind.PRIVATE
                chat.userId = type.optLong("user_id", 0L)
            }
            "chatTypeBasicGroup" -> chat.kind = ChatKind.GROUP
            "chatTypeSupergroup" -> chat.kind = if (type.optBoolean("is_channel", false)) ChatKind.CHANNEL else ChatKind.GROUP
        }
        val small = c.obj("photo").obj("small")
        chat.photoFile = small.optInt("id", 0)
        completedPath(small).takeIf { it.isNotEmpty() }?.let { files[chat.photoFile] = it }
        chats[id] = chat
    }

    private fun mainPosition(arr: JSONArray?): Pair<Long, Boolean>? {
        if (arr == null) return null
        for (i in 0 until arr.length()) {
            val p = arr.optJSONObject(i) ?: continue
            if (p.obj("list").kind() == "chatListMain") return p.optLong("order", 0L) to p.optBoolean("is_pinned", false)
        }
        return null
    }
}

fun completedPath(file: JSONObject): String {
    val local = file.obj("local")
    return if (local.optBoolean("is_downloading_completed", false)) local.str("path") else ""
}

/** One-line preview of any content type. */
fun summarize(content: JSONObject): String {
    val caption = content.obj("caption").str("text")
    fun with(tag: String) = if (caption.isEmpty()) tag else "$tag $caption"
    return when (content.kind()) {
        "messageText" -> content.obj("text").str("text")
        "messagePhoto" -> with("[Photo]")
        "messageVideo" -> with("[Video]")
        "messageAnimation" -> with("[GIF]")
        "messageAudio" -> with("[Audio]")
        "messageVoiceNote" -> with("[Voice message]")
        "messageVideoNote" -> "[Video message]"
        "messageDocument" -> content.obj("document").str("file_name").let { if (it.isEmpty()) with("[File]") else "[File] $it" }
        "messageSticker" -> "${content.obj("sticker").str("emoji")} Sticker".trim()
        "messageLocation", "messageVenue" -> "[Location]"
        "messageContact" -> "[Contact]"
        "messagePoll" -> "[Poll] ${content.obj("poll").obj("question").str("text")}"
        "" -> ""
        else -> "[Message]"
    }
}

/** Text of a bubble: the text itself, or the caption of a media message. */
fun messageText(content: JSONObject): String = when (content.kind()) {
    "messageText" -> content.obj("text").str("text")
    "messageSticker", "messageVideoNote" -> ""
    "messageLocation", "messageVenue", "messageContact", "messagePoll" -> summarize(content)
    "" -> ""
    else -> if (content.has("caption")) content.obj("caption").str("text") else summarize(content)
}

fun parseMedia(content: JSONObject): Msg {
    // A throw-away Msg used only as a carrier of the media fields.
    val m = Msg(0, 0, 0, "", 0, false, false)
    fun file(holder: String, field: String, kind: Int) {
        val h = content.obj(holder)
        val f = h.obj(field)
        m.mediaKind = kind
        m.fileId = f.optInt("id", 0)
        m.path = completedPath(f)
        m.size = f.optLong("size", 0L)
        m.name = h.str("file_name")
        m.width = h.optInt("width", 0)
        m.height = h.optInt("height", 0)
    }
    when (content.kind()) {
        "messagePhoto" -> {
            val sizes = content.obj("photo").optJSONArray("sizes")
            var best: JSONObject? = null
            var smallest: JSONObject? = null
            if (sizes != null) for (i in 0 until sizes.length()) {
                val s = sizes.optJSONObject(i) ?: continue
                val w = s.optInt("width", 0)
                if (w <= 1000 && (best == null || w > best.optInt("width", 0))) best = s
                if (smallest == null || w < smallest.optInt("width", Int.MAX_VALUE)) smallest = s
            }
            val pick = best ?: smallest
            if (pick != null) {
                val f = pick.obj("photo")
                m.mediaKind = MediaKind.PHOTO
                m.fileId = f.optInt("id", 0)
                m.path = completedPath(f)
                m.size = f.optLong("size", 0L)
                m.width = pick.optInt("width", 0)
                m.height = pick.optInt("height", 0)
            }
        }
        "messageVideo" -> file("video", "video", MediaKind.VIDEO)
        "messageAnimation" -> file("animation", "animation", MediaKind.VIDEO)
        "messageDocument" -> file("document", "document", MediaKind.FILE)
        "messageAudio" -> file("audio", "audio", MediaKind.FILE)
        "messageVoiceNote" -> file("voice_note", "voice", MediaKind.VOICE)
        "messageSticker" -> {
            m.mediaKind = MediaKind.STICKER
            m.emoji = content.obj("sticker").str("emoji")
        }
    }
    return m
}

fun parseMessage(j: JSONObject): Msg {
    val sid = j.obj("sender_id")
    val sender = if (sid.kind() == "messageSenderUser") sid.optLong("user_id", 0L) else sid.optLong("chat_id", 0L)
    val content = j.obj("content")
    val media = parseMedia(content)
    return Msg(
        id = j.optLong("id", 0L),
        chatId = j.optLong("chat_id", 0L),
        sender = sender,
        text = messageText(content),
        date = j.optLong("date", 0L),
        outgoing = j.optBoolean("is_outgoing", false),
        pending = j.has("sending_state") && !j.isNull("sending_state"),
        mediaKind = media.mediaKind,
        fileId = media.fileId,
        path = media.path,
        name = media.name,
        size = media.size,
        width = media.width,
        height = media.height,
        emoji = media.emoji,
    )
}
