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
    /** basic-group or supergroup id (0 for private chats). */
    var typeId: Long = 0,
    var isSuper: Boolean = false,
    var photoFile: Int = 0,
    var archiveOrder: Long = 0,
    /** folder id -> order for every folder the chat is in. */
    var folders: Map<Long, Long> = emptyMap(),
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
    var replyTo: Long = 0,
    var edited: Boolean = false,
    var forwarded: Boolean = false,
    var canEdit: Boolean = false,
    var canDeleteAll: Boolean = false,
    /** "emoji count" chips; the emojis we chose ourselves are listed in [mine]. */
    var reactions: List<Pair<String, Int>> = emptyList(),
    var mine: Set<String> = emptySet(),
    var poll: Poll? = null,
    var views: Long = 0,
    var animated: Boolean = false,
    /** "" (static), gif, mp4, webm or tgs. */
    var anim: String = "",
    /** Formatting spans (UTF-16 offsets, same unit as Java strings). */
    var entities: List<Ent> = emptyList(),
    var link: String = "",
    /** Deleted on the server but kept visible this session ("keep deleted messages"). */
    var deleted: Boolean = false,
)

class Ent(val kind: String, val offset: Int, val length: Int, val url: String)

class PollOpt(val text: String, val votes: Int, val percent: Int, val chosen: Boolean)

class Poll(
    val id: Long,
    val question: String,
    val options: List<PollOpt>,
    val total: Int,
    val closed: Boolean,
    val multiple: Boolean,
)

/** `formattedText` in recent TDLib, a plain string in older ones. */
private fun richText(o: JSONObject, key: String): String =
    o.optJSONObject(key)?.optString("text", "") ?: o.optString(key, "")

fun parsePollBody(p: JSONObject): Poll {
    val opts = ArrayList<PollOpt>()
    val arr = p.optJSONArray("options")
    if (arr != null) for (i in 0 until arr.length()) {
        val o = arr.optJSONObject(i) ?: continue
        opts.add(PollOpt(richText(o, "text"), o.optInt("voter_count", 0), o.optInt("vote_percentage", 0), o.optBoolean("is_chosen", false)))
    }
    return Poll(
        p.optLong("id", 0L), richText(p, "question"), opts, p.optInt("total_voter_count", 0),
        p.optBoolean("is_closed", false), p.obj("type").optBoolean("allow_multiple_answers", false),
    )
}

/** Bit set returned by [Store.apply]: what the UI must redraw. */
object Change {
    const val NONE = 0
    const val CHATS = 1
    const val MESSAGES = 2
}

/** Only the chat list and the open chat live in memory (like the Rust client). */
class Store {
    val chats = HashMap<Long, Chat>()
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

    /** Chats with active stories, newest first. */
    var stories: List<StoryChat> = emptyList()

    /** Chat folders (id, name) in the user's order. */
    var folders: List<Pair<Long, String>> = emptyList()

    fun chatList(query: String = "", archived: Boolean = false, folder: Long = 0): List<Chat> {
        val q = query.trim().lowercase()
        fun key(c: Chat): Long = if (folder != 0L) c.folders[folder] ?: 0L else if (archived) c.archiveOrder else c.order
        return chats.values
            .filter { key(it) > 0 && (q.isEmpty() || it.title.lowercase().contains(q)) }
            .sortedWith(compareByDescending<Chat> { key(it) }.thenBy { it.id })
    }

    var keepDeleted = false

    /** Data saver: photos download only when the user taps them. */
    var dataSaver = false

    /** Pinned message of the open chat: id to one-line text. */
    var pinned: Pair<Long, String>? = null

    /** 0 ready, 1 connecting, 2 updating, 3 waiting for network. */
    var connection = 0

    fun totalUnread(): Int = chats.values.filter { it.order > 0 && !it.muted }.sumOf { it.unread }

    fun message(id: Long): Msg? = messages.firstOrNull { it.id == id }

    /** One-line description of a message (text or a media label). */
    fun preview(m: Msg): String = m.text.ifEmpty {
        when (m.mediaKind) {
            MediaKind.PHOTO -> "[Photo]"
            MediaKind.VIDEO -> "[Video]"
            MediaKind.FILE -> "[File] ${m.name}"
            MediaKind.VOICE -> "[Voice message]"
            MediaKind.STICKER -> m.emoji
            else -> ""
        }
    }

    fun replyPreview(m: Msg): String = if (m.replyTo == 0L) "" else message(m.replyTo)?.let { preview(it) } ?: ""

    fun oldestId(): Long = messages.firstOrNull { it.id > 0 }?.id ?: 0L

    /** Adds an older page at the top; keeps at most twice the window, dropping the newest side. */
    fun setHistoryOlder(chatId: Long, reply: JSONObject): Int {
        if (open != chatId) return 0
        val arr = reply.optJSONArray("messages") ?: return 0
        val before = messages.size
        keep = MAX_MESSAGES * 2
        for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { insert(parseMessage(it), trimOldest = false) }
        while (messages.size > keep) messages.removeAt(messages.size - 1)
        return messages.size - before
    }

    fun setOpen(id: Long?) {
        if (open != id) {
            open = id
            messages.clear()
            search.clear()
            pinned = null
            keep = MAX_MESSAGES
        }
    }

    private var keep = MAX_MESSAGES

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

    private fun insert(m: Msg, trimOldest: Boolean = true) {
        if (m.chatId != open) return
        if (m.fileId != 0 && m.path.isNotEmpty()) files[m.fileId] = m.path
        var lo = 0
        var hi = messages.size
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (messages[mid].id < m.id) lo = mid + 1 else hi = mid
        }
        if (lo < messages.size && messages[lo].id == m.id) messages[lo] = m else messages.add(lo, m)
        while (trimOldest && messages.size > keep) messages.removeAt(0)
    }

    /** File ids worth downloading now (photos of the open chat, list avatars), each once. */
    fun pendingDownloads(): List<Int> {
        val want = ArrayList<Int>()
        for ((idx, m) in messages.withIndex()) {
            if (m.fileId != 0 && ((m.mediaKind == MediaKind.PHOTO && !dataSaver) || (m.mediaKind == MediaKind.STICKER && !m.animated) ||
                    (m.animated && m.anim != "tgs" && m.size <= 3_000_000 && messages.size - idx <= 20) ||
                    (m.mediaKind == MediaKind.VOICE && m.size < 1_000_000))) want.add(m.fileId)
        }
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
                val pos = listPosition(u.optJSONArray("positions"), "chatListMain")
                val arch = listPosition(u.optJSONArray("positions"), "chatListArchive")
                return withChat(chatId) {
                    it.lastText = summarize(last.obj("content"))
                    it.lastDate = last.optLong("date", 0L)
                    it.order = pos?.first ?: 0L
                    it.pinned = pos?.second ?: false
                    it.archiveOrder = arch?.first ?: 0L
                    it.folders = folderPositions(u.optJSONArray("positions"))
                }
            }
            "updateChatPosition" -> {
                val p = u.obj("position")
                val which = p.obj("list").kind()
                if (which == "chatListFolder") {
                    val fid = p.obj("list").optLong("chat_folder_id", 0L)
                    val o = p.optLong("order", 0L)
                    return withChat(chatId) { it.folders = if (o > 0) it.folders + (fid to o) else it.folders - fid }
                }
                if (which != "chatListMain" && which != "chatListArchive") return Change.NONE
                return withChat(chatId) {
                    if (which == "chatListMain") {
                        it.order = p.optLong("order", 0L)
                        it.pinned = p.optBoolean("is_pinned", false)
                    } else {
                        it.archiveOrder = p.optLong("order", 0L)
                    }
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
            "updateMessageInteractionInfo" -> {
                val id = u.optLong("message_id", 0L)
                val m = messages.firstOrNull { it.id == id && it.chatId == chatId } ?: return Change.NONE
                val (chips, mine) = parseReactions(u.obj("interaction_info").obj("reactions"))
                m.reactions = chips
                m.mine = mine
                m.views = u.obj("interaction_info").optLong("view_count", 0L)
                return Change.MESSAGES
            }
            "updateChatFolders" -> {
                val arr = u.optJSONArray("chat_folders")
                val out = ArrayList<Pair<Long, String>>()
                if (arr != null) for (i in 0 until arr.length()) {
                    val f = arr.optJSONObject(i) ?: continue
                    val n = f.obj("name")
                    val name = n.obj("text").str("text").ifEmpty { n.str("text") }
                    out.add(f.optLong("id", 0L) to name)
                }
                folders = out
                return Change.CHATS
            }
            "updateChatActiveStories" -> {
                val a = u.obj("active_stories")
                val chatId = a.optLong("chat_id", 0L)
                val arr = a.optJSONArray("stories")
                val ids = ArrayList<Long>()
                if (arr != null) for (i in 0 until arr.length()) ids.add(arr.optJSONObject(i)?.optLong("story_id", 0L) ?: 0L)
                val rest = stories.filter { it.chatId != chatId }
                stories = if (chatId != 0L && ids.isNotEmpty())
                    (rest + StoryChat(chatId, a.optLong("order", 0L), a.optLong("max_read_story_id", 0L), ids)).sortedByDescending { it.order }
                else rest
                return Change.CHATS
            }
            "updatePoll" -> {
                val poll = parsePollBody(u.obj("poll"))
                var changed = false
                for (m in messages) if (m.poll?.id == poll.id) { m.poll = poll; changed = true }
                return if (changed) Change.MESSAGES else Change.NONE
            }
            "updateConnectionState" -> {
                val c = when (u.obj("state").kind()) {
                    "connectionStateReady" -> 0
                    "connectionStateUpdating" -> 2
                    "connectionStateWaitingForNetwork" -> 3
                    else -> 1
                }
                if (c == connection) return Change.NONE
                connection = c
                return Change.CHATS
            }
            "updateMessageEdited" -> {
                val id = u.optLong("message_id", 0L)
                val m = messages.firstOrNull { it.id == id && it.chatId == chatId } ?: return Change.NONE
                m.edited = true
                return Change.MESSAGES
            }
            "updateDeleteMessages" -> {
                if (!u.optBoolean("is_permanent", false)) return Change.NONE
                val ids = u.optJSONArray("message_ids") ?: return Change.NONE
                val set = HashSet<Long>()
                for (i in 0 until ids.length()) set.add(ids.optLong(i))
                if (keepDeleted) {
                    var any = false
                    for (m in messages) if (m.chatId == chatId && m.id in set && !m.deleted) { m.deleted = true; any = true }
                    return if (any) Change.MESSAGES else Change.NONE
                }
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
        val pos = listPosition(c.optJSONArray("positions"), "chatListMain")
        val arch = listPosition(c.optJSONArray("positions"), "chatListArchive")
        val last = c.obj("last_message")
        val type = c.obj("type")
        val chat = Chat(id)
        chat.title = c.str("title")
        chat.lastText = summarize(last.obj("content"))
        chat.lastDate = last.optLong("date", 0L)
        chat.unread = c.optInt("unread_count", 0)
        chat.order = pos?.first ?: 0L
        chat.pinned = pos?.second ?: false
        chat.archiveOrder = arch?.first ?: 0L
        chat.folders = folderPositions(c.optJSONArray("positions"))
        chat.muted = c.obj("notification_settings").optInt("mute_for", 0) > 0
        when (type.kind()) {
            "chatTypePrivate" -> {
                chat.kind = ChatKind.PRIVATE
                chat.userId = type.optLong("user_id", 0L)
            }
            "chatTypeSecret" -> {
                chat.kind = ChatKind.PRIVATE
                chat.userId = type.optLong("user_id", 0L)
                chat.title = "🔒 " + chat.title
            }
            "chatTypeBasicGroup" -> {
                chat.kind = ChatKind.GROUP
                chat.typeId = type.optLong("basic_group_id", 0L)
            }
            "chatTypeSupergroup" -> {
                chat.kind = if (type.optBoolean("is_channel", false)) ChatKind.CHANNEL else ChatKind.GROUP
                chat.typeId = type.optLong("supergroup_id", 0L)
                chat.isSuper = true
            }
        }
        val small = c.obj("photo").obj("small")
        chat.photoFile = small.optInt("id", 0)
        completedPath(small).takeIf { it.isNotEmpty() }?.let { files[chat.photoFile] = it }
        chats[id] = chat
    }

    private fun folderPositions(arr: JSONArray?): Map<Long, Long> {
        val out = HashMap<Long, Long>()
        if (arr != null) for (i in 0 until arr.length()) {
            val p = arr.optJSONObject(i) ?: continue
            val l = p.obj("list")
            val o = p.optLong("order", 0L)
            if (l.kind() == "chatListFolder" && o > 0) out[l.optLong("chat_folder_id", 0L)] = o
        }
        return out
    }

    private fun listPosition(arr: JSONArray?, list: String): Pair<Long, Boolean>? {
        if (arr == null) return null
        for (i in 0 until arr.length()) {
            val p = arr.optJSONObject(i) ?: continue
            if (p.obj("list").kind() == list) return p.optLong("order", 0L) to p.optBoolean("is_pinned", false)
        }
        return null
    }
}

fun completedPath(file: JSONObject): String {
    val local = file.obj("local")
    return if (local.optBoolean("is_downloading_completed", false)) local.str("path") else ""
}

/** One-line preview of any content type. */
fun locationText(content: JSONObject): String {
    val loc = if (content.kind() == "messageVenue") content.obj("venue").obj("location") else content.obj("location")
    if (!loc.has("latitude") || !loc.has("longitude")) return "[Location]"
    val lat = "%.5f".format(java.util.Locale.US, loc.optDouble("latitude"))
    val lon = "%.5f".format(java.util.Locale.US, loc.optDouble("longitude"))
    return "📍 $lat, $lon\nhttps://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=16/$lat/$lon"
}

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
        "messageLocation", "messageVenue" -> locationText(content)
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
    "messagePoll" -> ""
    "messageLocation", "messageVenue", "messageContact" -> summarize(content)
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
        "messageAnimation" -> {
            file("animation", "animation", MediaKind.VIDEO)
            m.animated = true
            m.anim = if (content.obj("animation").str("mime_type") == "image/gif") "gif" else "mp4"
        }
        "messageDocument" -> file("document", "document", MediaKind.FILE)
        "messageAudio" -> file("audio", "audio", MediaKind.FILE)
        "messageVoiceNote" -> file("voice_note", "voice", MediaKind.VOICE)
        "messageSticker" -> {
            val st = content.obj("sticker")
            val f = st.obj("sticker")
            m.mediaKind = MediaKind.STICKER
            m.emoji = st.str("emoji")
            m.fileId = f.optInt("id", 0)
            m.path = completedPath(f)
            m.size = f.optLong("size", 0L)
            m.width = st.optInt("width", 0)
            m.height = st.optInt("height", 0)
            m.anim = when (st.obj("format").kind()) {
                "stickerFormatTgs" -> "tgs"
                "stickerFormatWebm" -> "webm"
                else -> ""
            }
            m.animated = m.anim.isNotEmpty()
        }
    }
    return m
}

/** `messageReactions` -> (emoji, count) chips and the emojis chosen by us. Custom emoji are skipped. */
fun parseReactions(r: JSONObject): Pair<List<Pair<String, Int>>, Set<String>> {
    val arr = r.optJSONArray("reactions") ?: return emptyList<Pair<String, Int>>() to emptySet()
    val chips = ArrayList<Pair<String, Int>>()
    val mine = HashSet<String>()
    for (i in 0 until arr.length()) {
        val x = arr.optJSONObject(i) ?: continue
        val type = x.obj("type")
        if (type.kind() != "reactionTypeEmoji") continue
        val e = type.str("emoji")
        chips.add(e to x.optInt("total_count", 0))
        if (x.optBoolean("is_chosen", false)) mine.add(e)
    }
    return chips to mine
}

fun parseEntities(content: JSONObject): List<Ent> {
    val formatted = if (content.kind() == "messageText") content.obj("text") else content.obj("caption")
    val arr = formatted.optJSONArray("entities") ?: return emptyList()
    val out = ArrayList<Ent>()
    for (i in 0 until arr.length()) {
        val e = arr.optJSONObject(i) ?: continue
        val t = e.obj("type")
        out.add(Ent(t.kind().removePrefix("textEntityType"), e.optInt("offset", 0), e.optInt("length", 0), t.str("url")))
    }
    return out
}

fun parseLink(content: JSONObject): String {
    if (content.kind() != "messageText") return ""
    val p = content.obj("link_preview").let { if (it.length() > 0) it else content.obj("web_page") }
    val title = p.str("title")
    val d = p.obj("description").str("text").ifEmpty { p.str("description") }
    return listOf(title, d.take(120)).filter { it.isNotEmpty() }.joinToString("\n")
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
        replyTo = j.obj("reply_to").let { if (it.kind() == "messageReplyToMessage") it.optLong("message_id", 0L) else 0L },
        edited = j.optLong("edit_date", 0L) > 0,
        forwarded = j.has("forward_info") && !j.isNull("forward_info"),
        canEdit = j.optBoolean("can_be_edited", false),
        canDeleteAll = j.optBoolean("can_be_deleted_for_all_users", false),
        reactions = parseReactions(j.obj("interaction_info").obj("reactions")).first,
        mine = parseReactions(j.obj("interaction_info").obj("reactions")).second,
        poll = if (content.kind() == "messagePoll") parsePollBody(content.obj("poll")) else null,
        views = j.obj("interaction_info").optLong("view_count", 0L),
        animated = media.animated,
        anim = media.anim,
        entities = parseEntities(content),
        link = parseLink(content),
    )
}

class StoryChat(val chatId: Long, val order: Long, val maxRead: Long, val ids: List<Long>) {
    fun unread() = ids.any { it > maxRead }
    fun nextId(): Long? = ids.firstOrNull { it > maxRead } ?: ids.firstOrNull()
}

class StoryData(val title: String, val index: Int, val count: Int, val caption: String, val video: Boolean, val path: String)
