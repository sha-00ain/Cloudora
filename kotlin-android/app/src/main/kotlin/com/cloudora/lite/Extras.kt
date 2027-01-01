package com.cloudora.lite

import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.text.InputType
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.StyleSpan
import android.text.style.StrikethroughSpan
import android.text.style.TypefaceSpan
import android.text.style.URLSpan
import android.text.style.UnderlineSpan
import android.widget.EditText
import android.widget.Toast
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.security.SecureRandom

/** Extra actions of the batch round: message/chat menus, "More settings", PIN lock, update check. */
object Extras {
    private fun toast(ctx: Context, s: String) = Toast.makeText(ctx, s, Toast.LENGTH_SHORT).show()

    fun ask(ctx: Context, title: String, hint: String, number: Boolean = false, password: Boolean = false, ok: (String) -> Unit) {
        val e = EditText(ctx).apply {
            this.hint = hint
            if (password) inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            if (number) inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
        }
        AlertDialog.Builder(ctx).setTitle(title).setView(e)
            .setPositiveButton(R.string.ok) { _, _ -> ok(e.text.toString()) }
            .setNegativeButton(android.R.string.cancel, null).show()
    }

    fun info(ctx: Context, title: String, body: String) {
        AlertDialog.Builder(ctx).setTitle(title).setMessage(body).setPositiveButton(R.string.ok, null).show()
    }

    /** Shows Info texts (translation, invite link, members) coming from the session. */
    fun hook(ctx: Context, session: Session) {
        session.infoHandler = { body -> info(ctx, "", body) }
    }

    /** The chosen theme, recoloured with the user's own accent when set. */
    fun currentTheme(prefs: Prefs): AppTheme {
        val b = Themes.find(prefs.theme)
        val a = prefs.accent
        if (a == 0) return b
        val lum = { c: Int ->
            fun ch(v: Int): Double { val x = v / 255.0; return if (x <= 0.03928) x / 12.92 else Math.pow((x + 0.055) / 1.055, 2.4) }
            0.2126 * ch((c shr 16) and 255) + 0.7152 * ch((c shr 8) and 255) + 0.0722 * ch(c and 255)
        }
        val l = lum(a)
        val on = if ((1.05) / (l + 0.05) >= (l + 0.05) / 0.05) 0xFFFFFFFF.toInt() else 0xFF000000.toInt()
        return AppTheme(
            b.id, b.name, b.dark, b.bg, b.chatBg, b.headerBg, b.text, b.subtle,
            a, on, a, on, b.hover, b.bubbleIn, b.bubbleInText, a, on,
            b.divider, b.inputBg, b.badgeMuted, b.danger,
        )
    }

    // ---- rich text ----------------------------------------------------------------------

    /** Applies Telegram entities (UTF-16 offsets, same as Java strings) to [text]. */
    fun styled(text: String, ents: List<Ent>, linkColor: Int): CharSequence {
        if (ents.isEmpty()) return text
        val sb = SpannableStringBuilder(text)
        for (e in ents) {
            val s = e.offset
            val en = (e.offset + e.length).coerceAtMost(sb.length)
            if (s < 0 || s >= en) continue
            val span: Any? = when (e.kind) {
                "bold" -> StyleSpan(android.graphics.Typeface.BOLD)
                "italic" -> StyleSpan(android.graphics.Typeface.ITALIC)
                "underline" -> UnderlineSpan()
                "strike" -> StrikethroughSpan()
                "code", "pre" -> TypefaceSpan("monospace")
                "url" -> URLSpan(sb.substring(s, en).let { if (it.contains("://")) it else "https://$it" })
                "text_url" -> URLSpan(e.url)
                "mention" -> ForegroundColorSpan(linkColor)
                else -> null
            }
            if (span != null) sb.setSpan(span, s, en, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        return sb
    }

    fun linksOf(text: String, ents: List<Ent>): List<String> {
        val out = ArrayList<String>()
        for (e in ents) {
            if (e.kind == "text_url" && e.url.isNotEmpty()) out.add(e.url)
            if (e.kind == "url") {
                val end = (e.offset + e.length).coerceAtMost(text.length)
                if (e.offset in 0 until end) out.add(text.substring(e.offset, end))
            }
        }
        return out.filter { it.startsWith("http://", true) || it.startsWith("https://", true) }.distinct()
    }

    fun openLink(ctx: Context, url: String) {
        if (!(url.startsWith("http://", true) || url.startsWith("https://", true))) return
        try { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) } catch (_: Exception) {}
    }

    // ---- message menu additions ---------------------------------------------------------

    fun addMessageItems(ctx: Context, session: Session, m: Msg, labels: MutableList<String>, actions: MutableList<() -> Unit>) {
        val chatId = m.chatId
        if (m.text.isNotEmpty()) {
            labels.add(ctx.getString(R.string.translate))
            actions.add { session.translate(chatId, m.id, Prefs(ctx).lang.ifEmpty { java.util.Locale.getDefault().language }) }
            labels.add(ctx.getString(R.string.remind_me))
            actions.add { remindPicker(ctx, session, session.store.preview(m)) }
        }
        for (u in linksOf(m.text, m.entities).take(3)) {
            labels.add(ctx.getString(R.string.open_link) + ": " + u.removePrefix("https://").removePrefix("http://").take(32))
            actions.add { openLink(ctx, u) }
        }
        labels.add(ctx.getString(R.string.copy_link))
        actions.add {
            session.messageLink(chatId, m.id) { link ->
                val cm = ctx.getSystemService(android.content.ClipboardManager::class.java)
                cm.setPrimaryClip(android.content.ClipData.newPlainText("link", link))
                toast(ctx, ctx.getString(R.string.copied))
            }
        }
        labels.add(ctx.getString(R.string.message_info))
        actions.add {
            val who = if (m.outgoing) "me" else session.store.userName(m.sender)
            val body = "ID ${m.id}\n${java.util.Date(m.date * 1000)}\n$who" +
                (if (m.views > 0) "\n👁 ${m.views}" else "") + (if (m.edited) "\n✎" else "") + (if (m.forwarded) "\n↪" else "")
            info(ctx, ctx.getString(R.string.message_info), body)
        }
    }

    private fun remindPicker(ctx: Context, session: Session, text: String) {
        val now = System.currentTimeMillis() / 1000
        val opts = listOf(R.string.remind_10m to 600L, R.string.remind_1h to 3600L, R.string.remind_tomorrow to 86400L)
        AlertDialog.Builder(ctx).setTitle(R.string.remind_me)
            .setItems(opts.map { ctx.getString(it.first) }.toTypedArray()) { _, i ->
                session.remindMe(text, now + opts[i].second)
                toast(ctx, ctx.getString(R.string.reminder_set))
            }.show()
    }

    // ---- chat menu additions ------------------------------------------------------------

    fun addChatItems(ctx: Context, session: Session, c: Chat, labels: MutableList<String>, actions: MutableList<() -> Unit>) {
        if (c.kind == ChatKind.PRIVATE && c.userId != 0L) {
            labels.add(ctx.getString(R.string.delete_contact))
            actions.add {
                AlertDialog.Builder(ctx).setMessage(ctx.getString(R.string.delete_contact) + "?")
                    .setPositiveButton(R.string.ok) { _, _ -> session.removeContact(c.userId) }
                    .setNegativeButton(android.R.string.cancel, null).show()
            }
        }
        if (c.kind == ChatKind.GROUP || c.kind == ChatKind.CHANNEL) {
            labels.add(ctx.getString(R.string.members_list)); actions.add { session.members(c.id) }
            labels.add(ctx.getString(R.string.invite_link)); actions.add { session.inviteLink(c.id) }
            labels.add(ctx.getString(R.string.remove_member))
            actions.add {
                session.adminMembers(c.id) { list ->
                    AlertDialog.Builder(ctx).setTitle(R.string.remove_member)
                        .setItems(list.map { it.second }.toTypedArray()) { _, k -> session.banMember(c.id, list[k].first); toast(ctx, ctx.getString(R.string.done)) }.show()
                }
            }
            labels.add(ctx.getString(R.string.auto_delete)); actions.add { autoDelete(ctx, session, c.id) }
            labels.add(ctx.getString(R.string.leave_chat))
            actions.add {
                AlertDialog.Builder(ctx).setMessage(R.string.leave_confirm)
                    .setPositiveButton(R.string.leave_chat) { _, _ -> session.leaveChat(c.id) }
                    .setNegativeButton(android.R.string.cancel, null).show()
            }
        }
        labels.add(ctx.getString(R.string.export_chat)); actions.add { exportPicker(ctx, session, c) }
    }

    private fun autoDelete(ctx: Context, session: Session, chatId: Long) {
        val opts = listOf(R.string.auto_off to 0, R.string.auto_day to 86400, R.string.auto_week to 604800, R.string.auto_month to 2592000)
        AlertDialog.Builder(ctx).setTitle(R.string.auto_delete)
            .setItems(opts.map { ctx.getString(it.first) }.toTypedArray()) { _, i -> session.setAutoDelete(chatId, opts[i].second) }.show()
    }

    private fun exportPicker(ctx: Context, session: Session, c: Chat) {
        val items = arrayOf(ctx.getString(R.string.export_html), ctx.getString(R.string.export_json))
        AlertDialog.Builder(ctx).setTitle(R.string.export_chat).setItems(items) { _, i ->
            val html = i == 0
            val dir = ctx.getExternalFilesDir(null) ?: ctx.filesDir
            val file = java.io.File(dir, "chat-${c.id}.${if (html) "html" else "jsonl"}")
            session.exportChat(c.id, file, html) { info(ctx, ctx.getString(R.string.export_chat), it) }
        }.show()
    }

    // ---- More settings ------------------------------------------------------------------

    fun moreSettings(ctx: Context, session: Session, prefs: Prefs, onOpen: (Long) -> Unit, onTheme: () -> Unit, onProfilePhoto: () -> Unit, onLockChanged: () -> Unit) {
        val items = listOf(
            R.string.edit_name, R.string.edit_bio, R.string.edit_username, R.string.add_contact, R.string.create_group,
            R.string.search_public, R.string.proxy, R.string.proxy_off, R.string.keep_deleted, R.string.mute_words,
            R.string.quick_replies, R.string.app_lock, R.string.check_updates,
            R.string.accounts, R.string.secret_chat, R.string.custom_accent, R.string.set_profile_photo, R.string.mark_all_read, R.string.two_step, R.string.two_step_remove,
            R.string.data_saver, R.string.hide_stories, R.string.biometric, R.string.poll_create,
        )
        val labels = items.map { r ->
            val s = ctx.getString(r)
            when (r) {
                R.string.keep_deleted -> "$s: " + if (session.store.keepDeleted) "✓" else "–"
                R.string.mute_words -> "$s: ${prefs.muteWords}"
                R.string.app_lock -> "$s: " + if (prefs.lockHash.isNotEmpty()) "✓" else "–"
                R.string.data_saver -> "$s: " + if (prefs.dataSaver) "✓" else "–"
                R.string.hide_stories -> "$s: " + if (prefs.hideStories) "✓" else "–"
                R.string.biometric -> "$s: " + if (prefs.biometric) "✓" else "–"
                else -> s
            }
        }
        AlertDialog.Builder(ctx).setTitle(R.string.more_settings).setItems(labels.toTypedArray()) { _, i ->
            when (items[i]) {
                R.string.edit_name -> ask(ctx, ctx.getString(R.string.edit_name), "First Last") {
                    val p = it.trim().split(' ', limit = 2)
                    session.setName(p[0], p.getOrElse(1) { "" })
                }
                R.string.edit_bio -> ask(ctx, ctx.getString(R.string.edit_bio), "") { session.setBio(it) }
                R.string.edit_username -> ask(ctx, ctx.getString(R.string.edit_username), "@name") { session.setUsername(it) }
                R.string.add_contact -> ask(ctx, ctx.getString(R.string.add_contact), "+8801…, First Last") {
                    val p = it.split(',', limit = 2)
                    val names = p.getOrElse(1) { "" }.trim().split(' ', limit = 2)
                    session.addContact(p[0].trim(), names.getOrElse(0) { "" }, names.getOrElse(1) { "" })
                }
                R.string.create_group -> createGroup(ctx, session)
                R.string.search_public -> ask(ctx, ctx.getString(R.string.search_public), "") { q ->
                    session.searchPublic(q) { list ->
                        if (list.isEmpty()) toast(ctx, ctx.getString(R.string.not_found))
                        else AlertDialog.Builder(ctx).setTitle(R.string.search_public)
                            .setItems(list.map { it.second }.toTypedArray()) { _, k -> onOpen(list[k].first) }.show()
                    }
                }
                R.string.proxy -> ask(ctx, ctx.getString(R.string.proxy), ctx.getString(R.string.proxy_hint)) {
                    if (!session.setProxy(it)) toast(ctx, ctx.getString(R.string.proxy_bad))
                }
                R.string.proxy_off -> session.disableProxy()
                R.string.keep_deleted -> session.store.keepDeleted = !session.store.keepDeleted
                R.string.mute_words -> ask(ctx, ctx.getString(R.string.mute_words), "spam, promo") { prefs.muteWords = it }
                R.string.quick_replies -> quickReplyMenu(ctx, prefs)
                R.string.app_lock -> pinMenu(ctx, prefs, onLockChanged)
                R.string.check_updates -> checkUpdates(ctx)
                R.string.custom_accent -> ask(ctx, ctx.getString(R.string.custom_accent), "#3390ec") {
                    val h = it.trim().trimStart('#')
                    if (h == "-") { prefs.accent = 0; onTheme() }
                    else if (h.length == 6 && h.all { c -> c in "0123456789abcdefABCDEF" }) { prefs.accent = (0xFF000000 or h.toLong(16)).toInt(); onTheme() }
                    else toast(ctx, ctx.getString(R.string.not_found))
                }
                R.string.set_profile_photo -> onProfilePhoto()
                R.string.data_saver -> { prefs.dataSaver = !prefs.dataSaver; session.store.dataSaver = prefs.dataSaver }
                R.string.hide_stories -> prefs.hideStories = !prefs.hideStories
                R.string.biometric -> prefs.biometric = !prefs.biometric
                R.string.poll_create -> {
                    val chatId = session.store.open
                    if (chatId == null) toast(ctx, ctx.getString(R.string.poll_bad))
                    else ask(ctx, ctx.getString(R.string.poll_create), ctx.getString(R.string.poll_hint)) {
                        if (!session.sendPoll(chatId, it)) toast(ctx, ctx.getString(R.string.poll_bad))
                    }
                }
                R.string.accounts -> accountsDialog(ctx, prefs)
                R.string.secret_chat -> session.loadContacts { list ->
                    if (list.isEmpty()) toast(ctx, ctx.getString(R.string.no_contacts))
                    else AlertDialog.Builder(ctx).setTitle(R.string.secret_chat)
                        .setItems(list.map { it.second }.toTypedArray()) { _, k -> session.startSecretChat(list[k].first, onOpen) }.show()
                }
                R.string.mark_all_read -> { session.markAllRead(); toast(ctx, ctx.getString(R.string.done)) }
                R.string.two_step -> ask(ctx, ctx.getString(R.string.two_step_old), "", password = true) { o ->
                    ask(ctx, ctx.getString(R.string.two_step_set), "", password = true) { n ->
                        session.setPassword(if (o == "-") "" else o, n); toast(ctx, ctx.getString(R.string.two_step_done))
                    }
                }
                R.string.two_step_remove -> ask(ctx, ctx.getString(R.string.two_step_old), "", password = true) { o ->
                    session.setPassword(if (o == "-") "" else o, ""); toast(ctx, ctx.getString(R.string.two_step_done))
                }
            }
        }.show()
    }

    /** Account switcher: one TDLib instance at a time, so extra accounts cost no RAM while unused. */
    private fun accountsDialog(ctx: Context, prefs: Prefs) {
        val all = listOf(0 to "Main") + prefs.accountList
        val labels = all.map { (if (it.first == prefs.account) "✓ " else "") + it.second } +
            ctx.getString(R.string.add_account) + ctx.getString(R.string.remove_account)
        AlertDialog.Builder(ctx).setTitle(ctx.getString(R.string.accounts) + " · " + ctx.getString(R.string.account_switch_note))
            .setItems(labels.toTypedArray()) { _, i ->
                when {
                    i < all.size -> switchAccount(ctx, prefs, all[i].first)
                    i == all.size -> {
                        val id = (all.maxOf { it.first }) + 1
                        prefs.accountList = prefs.accountList + (id to "Account $id")
                        switchAccount(ctx, prefs, id)
                    }
                    else -> {
                        val removable = prefs.accountList.filter { it.first != prefs.account }
                        AlertDialog.Builder(ctx).setTitle(R.string.remove_account)
                            .setItems(removable.map { it.second }.toTypedArray()) { _, k ->
                                val id = removable[k].first
                                prefs.accountList = prefs.accountList.filter { it.first != id }
                                java.io.File(ctx.filesDir, "tdlib-$id").deleteRecursively()
                                java.io.File(ctx.filesDir, "files-$id").deleteRecursively()
                                toast(ctx, ctx.getString(R.string.done))
                            }.show()
                    }
                }
            }.show()
    }

    private fun switchAccount(ctx: Context, prefs: Prefs, id: Int) {
        if (id == prefs.account) return
        prefs.account = id
        BackgroundService.sync(ctx, false)
        val i = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: return
        ctx.startActivity(Intent.makeRestartActivityTask(i.component))
        Runtime.getRuntime().exit(0)
    }

    /** Remembers the signed-in user's name as the label of the active account. */
    fun labelAccount(prefs: Prefs, name: String) {
        if (name.isEmpty() || prefs.account == 0) return
        prefs.accountList = prefs.accountList.map { if (it.first == prefs.account) it.first to name else it }
    }

    private fun createGroup(ctx: Context, session: Session) {
        session.loadContacts { list ->
            if (list.isEmpty()) { toast(ctx, ctx.getString(R.string.no_contacts)); return@loadContacts }
            AlertDialog.Builder(ctx).setTitle(R.string.create_group)
                .setItems(list.map { it.second }.toTypedArray()) { _, k ->
                    ask(ctx, ctx.getString(R.string.create_group), "Name") { name ->
                        session.createGroup(name.trim().ifEmpty { "Group" }, list[k].first) { }
                    }
                }.show()
        }
    }

    private fun quickReplyMenu(ctx: Context, prefs: Prefs) {
        AlertDialog.Builder(ctx).setTitle(R.string.quick_replies)
            .setItems(arrayOf(ctx.getString(R.string.add_quick_reply), ctx.getString(R.string.clear_quick_replies))) { _, i ->
                if (i == 0) ask(ctx, ctx.getString(R.string.add_quick_reply), "") { prefs.quickReplies = prefs.quickReplies + it.trim() }
                else prefs.quickReplies = emptyList()
            }.show()
    }

    // ---- composer helpers ---------------------------------------------------------------

    val EMOJI = listOf("😀", "😂", "😍", "🥰", "😎", "😢", "😡", "👍", "👎", "🙏", "🎉", "🔥", "❤", "💔", "🤔", "👀", "✅", "❌", "🙌", "💯")

    fun emojiPicker(ctx: Context, insert: (String) -> Unit) {
        AlertDialog.Builder(ctx).setTitle(R.string.emoji)
            .setItems(EMOJI.toTypedArray()) { _, i -> insert(EMOJI[i]) }.show()
    }

    fun quickReplyPicker(ctx: Context, prefs: Prefs, insert: (String) -> Unit) {
        val list = prefs.quickReplies
        if (list.isEmpty()) { quickReplyMenu(ctx, prefs); return }
        AlertDialog.Builder(ctx).setTitle(R.string.quick_replies)
            .setItems(list.toTypedArray()) { _, i -> insert(list[i]) }.show()
    }

    // ---- PIN lock -----------------------------------------------------------------------

    private fun hash(salt: String, pin: String): String {
        var d = (salt + pin).toByteArray()
        val md = MessageDigest.getInstance("SHA-256")
        repeat(20000) { d = md.digest(d + salt.toByteArray()) }
        return d.joinToString("") { "%02x".format(it) }
    }

    fun validPin(p: String) = p.length in 4..12 && p.all { it.isDigit() }

    private fun pinMenu(ctx: Context, prefs: Prefs, changed: () -> Unit) {
        if (prefs.lockHash.isNotEmpty()) {
            ask(ctx, ctx.getString(R.string.remove_pin), ctx.getString(R.string.enter_pin), true) {
                if (hash(prefs.lockSalt, it) == prefs.lockHash) { prefs.lockHash = ""; prefs.lockSalt = ""; changed() }
                else toast(ctx, ctx.getString(R.string.wrong_pin))
            }
        } else {
            ask(ctx, ctx.getString(R.string.set_pin), "", true) {
                if (!validPin(it)) { toast(ctx, ctx.getString(R.string.bad_pin)); return@ask }
                val salt = ByteArray(12).also { b -> SecureRandom().nextBytes(b) }.joinToString("") { b -> "%02x".format(b) }
                prefs.lockSalt = salt
                prefs.lockHash = hash(salt, it)
                changed()
            }
        }
    }

    /** Asks for the PIN until correct; [ok] runs once unlocked. */
    @android.annotation.SuppressLint("MissingPermission")
    @android.annotation.TargetApi(28)
    private fun biometric(ctx: Context, d: AlertDialog, ok: () -> Unit) {
        try {
            val cb = android.os.CancellationSignal()
            d.setOnDismissListener { cb.cancel() }
            android.hardware.biometrics.BiometricPrompt.Builder(ctx)
                .setTitle(ctx.getString(R.string.biometric))
                .setNegativeButton(ctx.getString(android.R.string.cancel), ctx.mainExecutor) { _, _ -> }
                .build()
                .authenticate(cb, ctx.mainExecutor, object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) {
                        if (d.isShowing) { d.dismiss(); ok() }
                    }
                })
        } catch (_: Exception) {}
    }

    fun unlock(ctx: Context, prefs: Prefs, ok: () -> Unit, cancel: () -> Unit) {
        val e = EditText(ctx).apply {
            hint = ctx.getString(R.string.enter_pin)
            inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
        }
        val d = AlertDialog.Builder(ctx).setTitle(R.string.enter_pin).setView(e).setCancelable(false)
            .setPositiveButton(R.string.ok, null)
            .setNegativeButton(android.R.string.cancel) { _, _ -> cancel() }.create()
        d.setOnShowListener {
            if (prefs.biometric && ctx is android.app.Activity && android.os.Build.VERSION.SDK_INT >= 28) biometric(ctx, d, ok)
            d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                if (hash(prefs.lockSalt, e.text.toString()) == prefs.lockHash) { d.dismiss(); ok() }
                else { e.setText(""); e.error = ctx.getString(R.string.wrong_pin) }
            }
        }
        d.show()
    }

    // ---- update check -------------------------------------------------------------------

    fun checkUpdates(ctx: Context) {
        val current = try { ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName ?: "0" } catch (_: Exception) { "0" }
        val h = android.os.Handler(android.os.Looper.getMainLooper())
        Thread {
            var tag = ""
            try {
                val c = URL("https://api.github.com/repos/sha-00ain/Cloudora/releases/latest").openConnection() as HttpURLConnection
                c.connectTimeout = 8000; c.readTimeout = 8000
                c.setRequestProperty("User-Agent", "Cloudora")
                tag = org.json.JSONObject(c.inputStream.bufferedReader().readText()).optString("tag_name", "").trimStart('v', 'V')
            } catch (_: Exception) {}
            h.post {
                if (tag.isNotEmpty() && newer(tag, current)) {
                    AlertDialog.Builder(ctx).setMessage(ctx.getString(R.string.update_available, tag))
                        .setPositiveButton(R.string.open_link) { _, _ -> openLink(ctx, "https://github.com/sha-00ain/Cloudora/releases/latest") }
                        .setNegativeButton(android.R.string.cancel, null).show()
                } else toast(ctx, ctx.getString(R.string.up_to_date))
            }
        }.start()
    }

    private fun newer(a: String, b: String): Boolean {
        fun parts(s: String) = s.split('.', '-').map { it.takeWhile { c -> c.isDigit() }.toIntOrNull() ?: 0 }
        val x = parts(a); val y = parts(b)
        for (i in 0 until maxOf(x.size, y.size)) {
            val p = x.getOrElse(i) { 0 }; val q = y.getOrElse(i) { 0 }
            if (p != q) return p > q
        }
        return false
    }
}
