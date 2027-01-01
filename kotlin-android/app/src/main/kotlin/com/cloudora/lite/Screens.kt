package com.cloudora.lite

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.PopupMenu
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView

// ---------------------------------------------------------------------------------
// Small view factories (programmatic UI: no XML inflation, no AppCompat, less RAM).
// ---------------------------------------------------------------------------------

fun text(ctx: Context, s: CharSequence, sp: Float, color: Int, bold: Boolean = false): TextView =
    TextView(ctx).apply {
        text = s
        textSize = sp
        setTextColor(color)
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }

fun iconButton(ctx: Context, res: Int, tint: Int, onClick: () -> Unit): ImageButton =
    ImageButton(ctx).apply {
        setImageResource(res)
        setColorFilter(tint)
        background = null
        layoutParams = LinearLayout.LayoutParams(ctx.dp(44), ctx.dp(44))
        setOnClickListener { onClick() }
    }

fun field(ctx: Context, t: AppTheme, hint: String, secret: Boolean = false): EditText =
    EditText(ctx).apply {
        this.hint = hint
        setHintTextColor(t.subtle)
        setTextColor(t.text)
        textSize = 16f
        setSingleLine(true)
        inputType = if (secret) InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD else InputType.TYPE_CLASS_TEXT
        background = roundRect(t.inputBg, ctx.dp(22).toFloat()).apply { setStroke(ctx.dp(1), t.divider) }
        setPadding(ctx.dp(16), 0, ctx.dp(16), 0)
    }

fun primaryButton(ctx: Context, t: AppTheme, label: String, flat: Boolean = false, onClick: () -> Unit): TextView =
    TextView(ctx).apply {
        text = label
        textSize = 15f
        typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        setTextColor(if (flat) t.accent else t.accentText)
        background = if (flat) null else roundRect(t.accent, ctx.dp(10).toFloat())
        setPadding(ctx.dp(20), 0, ctx.dp(20), 0)
        setOnClickListener { onClick() }
    }

// ---------------------------------------------------------------------------------
// Login: phone -> code -> password
// ---------------------------------------------------------------------------------

class AuthScreen(ctx: Context, private val t: AppTheme) : LinearLayout(ctx) {
    private val title = text(ctx, "", 26f, t.text, true)
    private val sub = text(ctx, "", 14f, t.subtle)
    private val notice = text(ctx, "", 13f, t.danger)
    private lateinit var input: EditText
    private var tagButton: TextView? = null
    private var onSubmit: (String) -> Unit = {}

    init {
        orientation = VERTICAL
        gravity = Gravity.CENTER
        setPadding(ctx.dp(28), ctx.dp(24), ctx.dp(28), ctx.dp(24))
        setBackgroundColor(t.bg)
        val logo = AvatarView(ctx).apply { bind("C", "", t.accent, t.accentText) }
        addView(logo, LayoutParams(ctx.dp(96), ctx.dp(96)))
        title.gravity = Gravity.CENTER
        sub.gravity = Gravity.CENTER
        notice.gravity = Gravity.CENTER
        addView(title, lp(top = 16))
        addView(sub, lp(top = 8))
        input = field(ctx, t, "")
        addView(input, LayoutParams(LayoutParams.MATCH_PARENT, ctx.dp(48)).apply { topMargin = ctx.dp(20) })
        val button = primaryButton(ctx, t, "") { onSubmit(input.text.toString()) }
        button.id = View.generateViewId()
        addView(button, LayoutParams(LayoutParams.MATCH_PARENT, ctx.dp(48)).apply { topMargin = ctx.dp(14) })
        addView(notice, lp(top = 12))
        input.setOnEditorActionListener { _, a, _ ->
            if (a == EditorInfo.IME_ACTION_DONE || a == EditorInfo.IME_ACTION_SEND) {
                onSubmit(input.text.toString())
                true
            } else {
                false
            }
        }
        input.imeOptions = EditorInfo.IME_ACTION_DONE
        tagButton = button
    }

    private fun lp(top: Int) = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
        topMargin = context.dp(top)
    }

    fun show(titleRes: Int, subText: String, hintRes: Int, buttonRes: Int, secret: Boolean, submit: (String) -> Unit) {
        title.setText(titleRes)
        sub.text = subText
        notice.text = ""
        input.hint = context.getString(hintRes)
        input.setText("")
        input.inputType = when {
            secret -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            hintRes == R.string.code_hint -> InputType.TYPE_CLASS_NUMBER
            else -> InputType.TYPE_CLASS_PHONE
        }
        tagButton?.setText(buttonRes)
        onSubmit = submit
        input.requestFocus()
    }

    fun error(res: Int) {
        notice.setText(res)
    }
}

// ---------------------------------------------------------------------------------
// Chat list
// ---------------------------------------------------------------------------------

class ChatsScreen(
    ctx: Context,
    private val t: AppTheme,
    private val session: Session,
    private val onOpen: (Long) -> Unit,
    private val onSettings: () -> Unit,
) : LinearLayout(ctx) {
    private var query = ""
    private var archived = false
    private var folder = 0L
    private val chips = LinearLayout(ctx).apply { gravity = Gravity.CENTER_VERTICAL }
    private val storyChips = LinearLayout(ctx).apply { gravity = Gravity.CENTER_VERTICAL }
    private var rows: List<Chat> = emptyList()
    private val empty = text(ctx, ctx.getString(R.string.no_chats), 15f, t.subtle).apply { gravity = Gravity.CENTER }
    private val list = RecyclerView(ctx)
    private val banner = text(ctx, "", 12f, t.accentText, true).apply {
        gravity = Gravity.CENTER
        setBackgroundColor(t.accent)
        setPadding(0, ctx.dp(4), 0, ctx.dp(4))
        visibility = View.GONE
    }

    init {
        orientation = VERTICAL
        setBackgroundColor(t.bg)
        val bar = LinearLayout(ctx).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(ctx.dp(4), ctx.dp(6), ctx.dp(12), ctx.dp(6))
            setBackgroundColor(t.headerBg)
        }
        val more = iconButton(ctx, android.R.drawable.ic_menu_more, t.subtle) {}
        more.setOnClickListener {
            PopupMenu(ctx, more).apply {
                menu.add(0, 1, 0, R.string.new_chat)
                menu.add(0, 2, 1, if (archived) R.string.chats else R.string.archived_chats)
                menu.add(0, 4, 2, R.string.saved_messages)
                menu.add(0, 3, 3, R.string.settings)
                setOnMenuItemClickListener {
                    when (it.itemId) {
                        1 -> newChat()
                        4 -> session.openSaved { onOpen(it) }
                        2 -> {
                            archived = !archived
                            if (archived) session.loadArchive()
                            refresh()
                        }
                        else -> onSettings()
                    }
                    true
                }
            }.show()
        }
        bar.addView(more)
        val search = field(ctx, t, ctx.getString(R.string.search))
        search.addTextChangedListener(object : android.text.TextWatcher {
            override fun afterTextChanged(s: android.text.Editable?) {
                query = s?.toString() ?: ""
                refresh()
            }
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
        })
        bar.addView(search, LayoutParams(0, ctx.dp(44), 1f))
        addView(bar, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        val body = FrameLayout(ctx)
        list.layoutManager = LinearLayoutManager(ctx)
        list.adapter = Adapter()
        list.setHasFixedSize(true)
        body.addView(list, FrameLayout.LayoutParams(-1, -1))
        body.addView(empty, FrameLayout.LayoutParams(-1, -1))
        addView(banner, 1, LayoutParams(-1, -2))
        addView(
            HorizontalScrollView(ctx).apply { isHorizontalScrollBarEnabled = false; addView(chips) },
            2, LayoutParams(-1, -2),
        )
        addView(
            HorizontalScrollView(ctx).apply { isHorizontalScrollBarEnabled = false; addView(storyChips) },
            3, LayoutParams(-1, -2),
        )
        addView(body, LayoutParams(-1, 0, 1f))
        refresh()
    }

    fun refresh() {
        val conn = session.store.connection
        banner.visibility = if (conn == 0) View.GONE else View.VISIBLE
        banner.text = context.getString(intArrayOf(0, R.string.connecting, R.string.updating, R.string.waiting_network)[conn])
        rebuildChips()
        rebuildStories()
        rows = session.store.chatList(query, archived, folder)
        empty.visibility = if (rows.isEmpty()) View.VISIBLE else View.GONE
        list.adapter?.notifyDataSetChanged()
    }

    /** "All chats" plus one chip per folder; hidden when the account has no folders. */
    private fun rebuildChips() {
        val folders = session.store.folders
        (chips.parent as? View)?.visibility = if (folders.isEmpty() || archived) View.GONE else View.VISIBLE
        if (folder != 0L && folders.none { it.first == folder }) folder = 0
        chips.removeAllViews()
        fun chip(label: String, id: Long) {
            val on = folder == id
            chips.addView(
                text(context, label, 14f, if (on) t.accentText else t.text, on).apply {
                    setPadding(context.dp(14), context.dp(6), context.dp(14), context.dp(6))
                    background = roundRect(if (on) t.accent else t.hover, context.dp(16).toFloat())
                    setOnClickListener {
                        folder = id
                        if (id != 0L) session.loadFolder(id)
                        refresh()
                    }
                },
                LayoutParams(-2, -2).apply { setMargins(context.dp(8), context.dp(6), 0, context.dp(6)) },
            )
        }
        chip(context.getString(R.string.all_chats), 0L)
        for ((id, name) in folders) chip(name, id)
    }

    private fun rebuildStories() {
        val list = session.store.stories
        (storyChips.parent as? View)?.visibility = if (list.isEmpty() || archived || Prefs(context).hideStories) View.GONE else View.VISIBLE
        storyChips.removeAllViews()
        for (sc in list.take(30)) {
            val unread = sc.unread()
            val name = session.store.chats[sc.chatId]?.title ?: "?"
            storyChips.addView(
                text(context, name, 13f, t.text, unread).apply {
                    setPadding(context.dp(12), context.dp(5), context.dp(12), context.dp(5))
                    background = android.graphics.drawable.GradientDrawable().apply {
                        cornerRadius = context.dp(16).toFloat()
                        setStroke(context.dp(2), if (unread) t.accent else t.divider)
                    }
                    setOnClickListener { showStory(sc.chatId) }
                },
                LayoutParams(-2, -2).apply { setMargins(context.dp(8), context.dp(4), 0, context.dp(4)) },
            )
        }
    }

    private fun showStory(chatId: Long) {
        session.openStory(chatId) { d ->
            if (d == null || d.path.isEmpty()) {
                android.widget.Toast.makeText(context, R.string.unsupported_story, android.widget.Toast.LENGTH_SHORT).show()
                return@openStory
            }
            android.widget.Toast.makeText(context, "${d.title} ${d.index + 1}/${d.count}" + if (d.caption.isEmpty()) "" else " – ${d.caption}", android.widget.Toast.LENGTH_LONG).show()
            if (d.video) Anim.playLoop(context, d.path) else PhotoViewer.show(context, d.path)
        }
    }

    private fun newChat() {
        session.loadContacts { list ->
            if (list.isEmpty()) {
                android.widget.Toast.makeText(context, R.string.no_contacts, android.widget.Toast.LENGTH_SHORT).show()
                return@loadContacts
            }
            android.app.AlertDialog.Builder(context)
                .setTitle(R.string.new_chat)
                .setItems(list.map { it.second }.toTypedArray()) { _, i -> session.startChat(list[i].first) { onOpen(it) } }
                .show()
        }
    }

    private fun chatMenu(c: Chat) {
        val ctx = context
        val labels = arrayListOf(
            ctx.getString(if (c.pinned) R.string.unpin else R.string.pin),
            ctx.getString(if (c.muted) R.string.unmute else R.string.mute),
            ctx.getString(if (c.archiveOrder > 0) R.string.unarchive else R.string.archive),
            ctx.getString(R.string.mark_unread),
        )
        val actions = arrayListOf<() -> Unit>(
            { session.setPinned(c.id, !c.pinned) },
            { session.setMuted(c.id, !c.muted) },
            { session.setArchived(c.id, c.archiveOrder == 0L) },
            { session.markUnread(c.id) },
        )
        Extras.addChatItems(ctx, session, c, labels, actions)
        android.app.AlertDialog.Builder(ctx).setTitle(c.title).setItems(labels.toTypedArray()) { _, i -> actions[i]() }
            .show()
    }

    private inner class Holder(val root: LinearLayout) : RecyclerView.ViewHolder(root) {
        val avatar = AvatarView(root.context)
        val title = text(root.context, "", 16f, t.text, true).apply { setSingleLine(true); ellipsize = android.text.TextUtils.TruncateAt.END }
        val time = text(root.context, "", 12f, t.subtle)
        val preview = text(root.context, "", 14f, t.subtle).apply { setSingleLine(true); ellipsize = android.text.TextUtils.TruncateAt.END }
        val badge = text(root.context, "", 12f, t.accentText, true).apply { gravity = Gravity.CENTER }
        init {
            val c = root.context
            root.orientation = HORIZONTAL
            root.gravity = Gravity.CENTER_VERTICAL
            root.setPadding(c.dp(10), c.dp(8), c.dp(12), c.dp(8))
            root.addView(avatar, LayoutParams(c.dp(54), c.dp(54)))
            val col = LinearLayout(c).apply { orientation = VERTICAL }
            val l1 = LinearLayout(c).apply { gravity = Gravity.CENTER_VERTICAL }
            l1.addView(title, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
            l1.addView(time)
            val l2 = LinearLayout(c).apply { gravity = Gravity.CENTER_VERTICAL }
            l2.addView(preview, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
            l2.addView(badge, LayoutParams(LayoutParams.WRAP_CONTENT, c.dp(22)).apply { leftMargin = c.dp(8) })
            col.addView(l1)
            col.addView(l2, LayoutParams(-1, -2).apply { topMargin = c.dp(3) })
            root.addView(col, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply { leftMargin = c.dp(12) })
        }
    }

    private inner class Adapter : RecyclerView.Adapter<Holder>() {
        override fun getItemCount() = rows.size
        override fun onCreateViewHolder(p: ViewGroup, v: Int): Holder {
            val r = LinearLayout(p.context)
            r.layoutParams = RecyclerView.LayoutParams(-1, -2)
            r.setBackgroundResource(android.R.drawable.list_selector_background)
            return Holder(r)
        }
        override fun onBindViewHolder(h: Holder, i: Int) {
            val c = rows[i]
            val ctx = h.root.context
            h.avatar.bind(c.title, session.store.avatarPath(c), t.accent, t.accentText)
            h.title.text = c.title
            h.time.text = (if (c.pinned && !archived) "📌 " else "") + Times.listTime(ctx, c.lastDate)
            h.preview.text = c.lastText
            if (c.unread > 0) {
                h.badge.visibility = View.VISIBLE
                h.badge.text = if (c.unread > 999) "999+" else c.unread.toString()
                h.badge.background = roundRect(if (c.muted) t.badgeMuted else t.accent, ctx.dp(11).toFloat())
                h.badge.setPadding(ctx.dp(7), 0, ctx.dp(7), 0)
            } else {
                h.badge.visibility = View.GONE
            }
            h.root.setOnClickListener { onOpen(c.id) }
            h.root.setOnLongClickListener { chatMenu(c); true }
        }
    }
}

// ---------------------------------------------------------------------------------
// Conversation
// ---------------------------------------------------------------------------------

private class Item(val day: String?, val msg: Msg?)

class ChatScreen(
    ctx: Context,
    private val t: AppTheme,
    private val session: Session,
    private val prefs: Prefs,
    private val onBack: () -> Unit,
    private val onPickPhoto: () -> Unit,
    private val onPickFile: () -> Unit,
    private val onOpenMedia: (Int) -> Unit,
    private val onRequestMic: () -> Unit,
) : LinearLayout(ctx) {
    private val recorder = VoiceRecorder(ctx)
    private val avatar = AvatarView(ctx)
    private val title = text(ctx, "", 17f, t.text, true).apply { setSingleLine(true) }
    private val subtitle = text(ctx, "", 13f, t.subtle).apply { setSingleLine(true) }
    private val list = RecyclerView(ctx)
    private val input = EditText(ctx)
    private val searchBar = LinearLayout(ctx)
    private val searchInput = field(ctx, t, ctx.getString(R.string.search_in_chat))
    private val info = text(ctx, "", 14f, t.text).apply { setPadding(ctx.dp(16), ctx.dp(10), ctx.dp(16), ctx.dp(10)) }
    private var items: List<Item> = emptyList()
    private var searching = false
    private var replyTo = 0L
    private var editing = 0L
    private var oldestShown = 0L
    private val drafts = HashMap<Long, String>()
    private val pinnedBar = text(ctx, "", 13f, t.subtle).apply { setSingleLine(true); ellipsize = android.text.TextUtils.TruncateAt.END; setPadding(ctx.dp(16), ctx.dp(6), ctx.dp(16), ctx.dp(6)); visibility = View.GONE }
    private val selected = LinkedHashSet<Long>()
    private val selectBar = LinearLayout(ctx)
    private val selectText = text(ctx, "", 15f, t.text)
    private val banner = LinearLayout(ctx)
    private val bannerText = text(ctx, "", 13f, t.subtle).apply { setSingleLine(true) }

    init {
        orientation = VERTICAL
        setBackgroundColor(t.chatBg)
        val header = LinearLayout(ctx).apply {
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(t.headerBg)
            setPadding(ctx.dp(4), ctx.dp(6), ctx.dp(4), ctx.dp(6))
        }
        header.addView(text(ctx, "←", 22f, t.subtle).apply {
            gravity = Gravity.CENTER
            setOnClickListener { onBack() }
        }, LayoutParams(ctx.dp(44), ctx.dp(44)))
        header.addView(avatar, LayoutParams(ctx.dp(40), ctx.dp(40)))
        val col = LinearLayout(ctx).apply { orientation = VERTICAL }
        col.addView(title)
        col.addView(subtitle)
        header.addView(col, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply { leftMargin = ctx.dp(10) })
        header.addView(iconButton(ctx, android.R.drawable.ic_menu_search, t.subtle) { toggleSearch() })
        header.addView(iconButton(ctx, android.R.drawable.ic_menu_info_details, t.subtle) { toggleInfo() })
        addView(header, LayoutParams(-1, -2))

        searchBar.apply {
            visibility = View.GONE
            setBackgroundColor(t.headerBg)
            setPadding(ctx.dp(12), ctx.dp(4), ctx.dp(12), ctx.dp(8))
        }
        searchBar.addView(searchInput, LayoutParams(-1, ctx.dp(44)))
        searchInput.addTextChangedListener(object : android.text.TextWatcher {
            override fun afterTextChanged(s: android.text.Editable?) {
                val id = session.store.open ?: return
                session.searchInChat(id, s?.toString() ?: "")
            }
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
        })
        addView(searchBar, LayoutParams(-1, -2))

        info.setBackgroundColor(t.headerBg)
        info.visibility = View.GONE
        addView(info, LayoutParams(-1, -2))
        pinnedBar.setBackgroundColor(t.headerBg)
        addView(pinnedBar, LayoutParams(-1, -2))

        list.layoutManager = LinearLayoutManager(ctx).apply { stackFromEnd = true }
        list.adapter = Adapter()
        list.addOnScrollListener(object : RecyclerView.OnScrollListener() {
            override fun onScrolled(rv: RecyclerView, dx: Int, dy: Int) {
                if (dy < 0 && !rv.canScrollVertically(-1)) session.loadOlder()
            }
        })
        addView(list, LayoutParams(-1, 0, 1f))

        banner.apply {
            visibility = View.GONE
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(t.headerBg)
            setPadding(ctx.dp(14), ctx.dp(4), ctx.dp(4), ctx.dp(0))
        }
        banner.addView(bannerText, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
        banner.addView(text(ctx, "✕", 18f, t.subtle).apply {
            gravity = Gravity.CENTER
            setOnClickListener { cancelCompose() }
        }, LayoutParams(ctx.dp(40), ctx.dp(36)))
        selectBar.apply {
            visibility = View.GONE
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(t.headerBg)
            setPadding(ctx.dp(14), ctx.dp(4), ctx.dp(4), ctx.dp(4))
        }
        selectBar.addView(selectText, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
        for ((icon, act) in listOf<Pair<String, () -> Unit>>("↪" to { forwardSelected() }, "🗑" to { deleteSelected() }, "✕" to { clearSelection() })) {
            selectBar.addView(text(ctx, icon, 20f, t.text).apply {
                gravity = Gravity.CENTER
                setOnClickListener { act() }
            }, LayoutParams(ctx.dp(44), ctx.dp(40)))
        }
        addView(selectBar, LayoutParams(-1, -2))
        addView(banner, LayoutParams(-1, -2))

        val bar = LinearLayout(ctx).apply {
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(t.headerBg)
            setPadding(ctx.dp(4), ctx.dp(6), ctx.dp(6), ctx.dp(6))
        }
        val attach = iconButton(ctx, android.R.drawable.ic_menu_add, t.subtle) {}
        attach.setOnClickListener {
            PopupMenu(ctx, attach).apply {
                menu.add(0, 1, 0, R.string.attach_photo)
                menu.add(0, 2, 1, R.string.attach_file)
                setOnMenuItemClickListener {
                    if (it.itemId == 1) onPickPhoto() else onPickFile()
                    true
                }
            }.show()
        }
        bar.addView(attach)
        input.apply {
            hint = ctx.getString(R.string.message)
            setHintTextColor(t.subtle)
            setTextColor(t.text)
            textSize = 16f
            maxLines = 5
            setRawInputType(InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES)
            imeOptions = EditorInfo.IME_ACTION_SEND
            background = roundRect(t.inputBg, ctx.dp(22).toFloat()).apply { setStroke(ctx.dp(1), t.divider) }
            setPadding(ctx.dp(16), ctx.dp(10), ctx.dp(16), ctx.dp(10))
            addTextChangedListener(object : android.text.TextWatcher {
                override fun afterTextChanged(s: android.text.Editable?) {
                    val id = session.store.open ?: return
                    if (editing != 0L) return
                    val v = s?.toString() ?: ""
                    if (v.isEmpty()) drafts.remove(id) else drafts[id] = v
                }
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
            })
            setOnEditorActionListener { _, a, _ ->
                if (a == EditorInfo.IME_ACTION_SEND && prefs.enterToSend) {
                    send()
                    true
                } else {
                    false
                }
            }
        }
        bar.addView(input, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
        fun insertText(s: String) { input.text.insert(input.selectionStart.coerceAtLeast(0), s) }
        bar.addView(text(ctx, "😊", 20f, t.subtle).apply {
            gravity = Gravity.CENTER
            setOnClickListener { Extras.emojiPicker(ctx, ::insertText) }
        }, LayoutParams(ctx.dp(36), ctx.dp(44)))
        bar.addView(text(ctx, "💬", 20f, t.subtle).apply {
            gravity = Gravity.CENTER
            setOnClickListener { Extras.quickReplyPicker(ctx, prefs, ::insertText) }
        }, LayoutParams(ctx.dp(36), ctx.dp(44)))
        val mic = text(ctx, "🎤", 22f, t.subtle).apply {
            gravity = Gravity.CENTER
            setOnTouchListener { v, e ->
                when (e.actionMasked) {
                    android.view.MotionEvent.ACTION_DOWN -> {
                        if (!recorder.supported) {
                            android.widget.Toast.makeText(ctx, R.string.err_generic, android.widget.Toast.LENGTH_SHORT).show()
                        } else if (ctx.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                            onRequestMic()
                        } else if (recorder.start()) {
                            v.alpha = 0.4f
                        }
                    }
                    android.view.MotionEvent.ACTION_UP -> {
                        v.alpha = 1f
                        val id = session.store.open
                        val r = recorder.finish()
                        if (r != null && id != null) session.sendVoice(id, r.first.absolutePath, r.second)
                        else android.widget.Toast.makeText(ctx, R.string.voice_record_hint, android.widget.Toast.LENGTH_SHORT).show()
                    }
                    android.view.MotionEvent.ACTION_CANCEL -> { v.alpha = 1f; recorder.cancel() }
                }
                true
            }
        }
        bar.addView(mic, LayoutParams(ctx.dp(40), ctx.dp(44)))
        val sendBtn = ImageButton(ctx).apply {
            setImageResource(android.R.drawable.ic_menu_send)
            setColorFilter(t.accentText)
            background = oval(t.accent)
            setOnClickListener { send(false) }
            // Long-press = send without sound (same gesture as Telegram).
            setOnLongClickListener { send(true); true }
        }
        bar.addView(sendBtn, LayoutParams(ctx.dp(44), ctx.dp(44)).apply { leftMargin = ctx.dp(6) })
        addView(bar, LayoutParams(-1, -2))
    }

    private fun send(silent: Boolean = false) {
        val id = session.store.open ?: return
        val text = input.text.toString()
        if (text.isBlank()) return
        if (editing != 0L) session.editText(id, editing, text)
        else if (silent) session.sendSilent(id, text, replyTo)
        else session.sendReply(id, text, replyTo)
        replyTo = 0
        editing = 0
        banner.visibility = View.GONE
        drafts.remove(id)
        input.setText("")
    }

    private fun cancelCompose() {
        val wasEditing = editing != 0L
        replyTo = 0
        editing = 0
        banner.visibility = View.GONE
        if (wasEditing) input.setText(drafts[session.store.open ?: 0L] ?: "")
    }

    private fun showBanner(label: String) {
        bannerText.text = label
        banner.visibility = View.VISIBLE
        input.requestFocus()
    }

    private fun messageMenu(m: Msg) {
        if (m.pending) return
        val ctx = context
        val chatId = session.store.open ?: return
        val labels = ArrayList<String>()
        val actions = ArrayList<() -> Unit>()
        for (e in listOf("❤", "👍", "😂")) {
            labels.add(e)
            actions.add { session.react(chatId, m.id, e, e !in m.mine) }
        }
        labels.add(ctx.getString(R.string.reply))
        actions.add {
            replyTo = m.id
            editing = 0
            showBanner(ctx.getString(R.string.reply) + ": " + session.store.preview(m).take(80).replace('\n', ' '))
        }
        if (m.canEdit && m.mediaKind == MediaKind.NONE) {
            labels.add(ctx.getString(R.string.edit))
            actions.add {
                editing = m.id
                replyTo = 0
                showBanner(ctx.getString(R.string.editing))
                input.setText(m.text)
                input.setSelection(input.text.length)
            }
        }
        if (m.text.isNotEmpty()) {
            labels.add(ctx.getString(R.string.copy))
            actions.add {
                val cm = ctx.getSystemService(android.content.ClipboardManager::class.java)
                cm.setPrimaryClip(android.content.ClipData.newPlainText("message", m.text))
            }
        }
        labels.add(ctx.getString(R.string.select_msgs))
        actions.add { toggleSelect(m.id) }
        Extras.addMessageItems(ctx, session, m, labels, actions)
        labels.add(ctx.getString(R.string.forward))
        actions.add { forwardPicker(chatId, m, false) }
        labels.add(ctx.getString(R.string.forward_no_author))
        actions.add { forwardPicker(chatId, m, true) }
        labels.add(ctx.getString(R.string.delete))
        actions.add { confirmDelete(chatId, m) }
        android.app.AlertDialog.Builder(ctx)
            .setItems(labels.toTypedArray()) { _, i -> actions[i]() }
            .show()
    }

    private fun toggleSelect(id: Long) {
        if (!selected.add(id)) selected.remove(id)
        selectBar.visibility = if (selected.isEmpty()) View.GONE else View.VISIBLE
        selectText.text = context.getString(R.string.selected_n, selected.size)
        list.adapter?.notifyDataSetChanged()
    }

    private fun clearSelection() {
        selected.clear()
        selectBar.visibility = View.GONE
        list.adapter?.notifyDataSetChanged()
    }

    private fun deleteSelected() {
        val chatId = session.store.open ?: return
        val ids = selected.toList()
        android.app.AlertDialog.Builder(context).setMessage(R.string.delete_confirm)
            .setPositiveButton(R.string.delete) { _, _ -> session.deleteMessages(chatId, ids, false); clearSelection() }
            .setNeutralButton(R.string.delete_for_all) { _, _ -> session.deleteMessages(chatId, ids, true); clearSelection() }
            .setNegativeButton(R.string.cancel, null).show()
    }

    private fun forwardSelected() {
        val from = session.store.open ?: return
        val ids = selected.toList()
        val chats = session.store.chatList().take(40)
        android.app.AlertDialog.Builder(context).setTitle(R.string.forward_to)
            .setItems(chats.map { it.title }.toTypedArray()) { _, i -> session.forwardMany(chats[i].id, from, ids, false); clearSelection() }
            .show()
    }

    private fun forwardPicker(from: Long, m: Msg, copy: Boolean) {
        val chats = session.store.chatList().take(40)
        android.app.AlertDialog.Builder(context)
            .setTitle(R.string.forward_to)
            .setItems(chats.map { it.title }.toTypedArray()) { _, i -> if (copy) session.forwardCopy(chats[i].id, from, m.id) else session.forward(chats[i].id, from, m.id) }
            .show()
    }

    private fun confirmDelete(chatId: Long, m: Msg) {
        val b = android.app.AlertDialog.Builder(context)
            .setMessage(R.string.delete_confirm)
            .setPositiveButton(R.string.delete) { _, _ -> session.deleteMessage(chatId, m.id, false) }
            .setNegativeButton(R.string.cancel, null)
        if (m.canDeleteAll) b.setNeutralButton(R.string.delete_for_all) { _, _ -> session.deleteMessage(chatId, m.id, true) }
        b.show()
    }

    private fun toggleSearch() {
        searching = !searching
        searchBar.visibility = if (searching) View.VISIBLE else View.GONE
        if (!searching) {
            searchInput.setText("")
            session.store.search.clear()
            refresh()
        } else {
            searchInput.requestFocus()
        }
    }

    private fun toggleInfo() {
        info.visibility = if (info.visibility == View.VISIBLE) View.GONE else View.VISIBLE
        refreshInfo()
    }

    private fun refreshInfo() {
        val id = session.store.open ?: return
        val d = session.details[id] ?: return
        val sb = StringBuilder()
        if (d.username.isNotEmpty()) sb.append(d.username).append('\n')
        if (d.phone.isNotEmpty()) sb.append(d.phone).append('\n')
        if (d.description.isNotEmpty()) sb.append(d.description)
        info.text = sb.toString().trim()
    }

    fun resetForNewChat(id: Long) {
        replyTo = 0
        editing = 0
        banner.visibility = View.GONE
        oldestShown = 0
        searching = false
        searchBar.visibility = View.GONE
        searchInput.setText("")
        info.visibility = View.GONE
        input.setText(drafts[id] ?: "")
    }

    fun refresh() {
        val st = session.store
        val chat = st.open?.let { st.chat(it) }
        if (chat != null) {
            title.text = chat.title
            subtitle.text = subtitleFor(chat)
            avatar.bind(chat.title, st.avatarPath(chat), t.accent, t.accentText)
            refreshInfo()
        }
        val pin = st.pinned
        pinnedBar.visibility = if (pin == null) View.GONE else View.VISIBLE
        if (pin != null) pinnedBar.text = "📌 " + context.getString(R.string.pinned) + ": " + pin.second.replace('\n', ' ')
        val src = if (searching && searchInput.text.isNotBlank()) st.search else st.messages
        val out = ArrayList<Item>(src.size + 8)
        var prev = 0L
        for (m in src) {
            if (prev == 0L || Times.isDifferentDay(prev, m.date)) out.add(Item(Times.dayLabel(context, m.date), null))
            prev = m.date
            out.add(Item(null, m))
        }
        val atEnd = !list.canScrollVertically(1)
        val oldest = st.oldestId()
        val anchor = oldestShown
        val olderPage = anchor != 0L && oldest != 0L && oldest < anchor
        oldestShown = oldest
        items = out
        list.adapter?.notifyDataSetChanged()
        if (olderPage) {
            val idx = out.indexOfFirst { it.msg?.id == anchor }
            if (idx >= 0) (list.layoutManager as LinearLayoutManager).scrollToPositionWithOffset(idx, 0)
        } else if (atEnd && out.isNotEmpty()) {
            list.scrollToPosition(out.size - 1)
        }
    }

    private fun subtitleFor(c: Chat): String {
        val ctx = context
        val st = session.store
        return when (c.kind) {
            ChatKind.PRIVATE -> when (val s = st.userStatus(c.userId)) {
                null -> ctx.getString(R.string.offline)
                else -> if (s.first) ctx.getString(R.string.online)
                else if (s.second > 0) ctx.getString(R.string.last_seen, Times.listTime(ctx, s.second))
                else ctx.getString(R.string.offline)
            }
            ChatKind.GROUP -> st.memberCount(c.id)?.let { ctx.getString(R.string.members, String.format("%,d", it)) } ?: ""
            ChatKind.CHANNEL -> st.memberCount(c.id)?.let { ctx.getString(R.string.subscribers, String.format("%,d", it)) } ?: ""
            else -> ""
        }
    }

    private fun bindPoll(h: Holder, m: Msg) {
        h.poll.removeAllViews()
        val p = m.poll
        h.poll.visibility = if (p == null) View.GONE else View.VISIBLE
        if (p == null) return
        val c = h.poll.context
        val fg = if (m.outgoing) t.bubbleOutText else t.bubbleInText
        h.poll.addView(text(c, "📊 " + p.question, 15f, fg, true))
        val show = p.closed || p.options.any { it.chosen }
        p.options.forEachIndexed { i, o ->
            val label = if (show) (if (o.chosen) "✔ " else "") + o.text + "  ${o.percent}%" else o.text
            h.poll.addView(text(c, label, 14f, fg, o.chosen).apply {
                setPadding(c.dp(10), c.dp(8), c.dp(10), c.dp(8))
                background = roundRect(t.hover, c.dp(8).toFloat())
                setOnClickListener { vote(m, p, i) }
            }, LayoutParams(-1, -2).apply { topMargin = c.dp(4) })
        }
        val meta = c.getString(R.string.poll_votes, String.format("%,d", p.total)) + if (p.closed) " · " + c.getString(R.string.poll_closed) else ""
        h.poll.addView(text(c, meta, 12f, t.subtle))
    }

    private fun vote(m: Msg, p: Poll, index: Int) {
        if (p.closed) return
        val id = session.store.open ?: return
        val chosen = p.options.indices.filter { p.options[it].chosen }.toMutableList()
        val next = if (p.multiple) {
            if (index in chosen) chosen.remove(index) else chosen.add(index)
            chosen
        } else if (chosen == listOf(index)) emptyList() else listOf(index)
        session.votePoll(id, m.id, next)
    }

    private inner class Holder(val root: FrameLayout) : RecyclerView.ViewHolder(root) {
        val bubble = LinearLayout(root.context).apply { orientation = VERTICAL }
        val sender = text(root.context, "", 13f, t.accent, true)
        val fwd = text(root.context, "", 12f, t.accent, true)
        val quote = text(root.context, "", 13f, t.subtle).apply { setSingleLine(true); ellipsize = android.text.TextUtils.TruncateAt.END }
        val reactions = text(root.context, "", 13f, t.text)
        val photo = ImageView(root.context).apply { scaleType = ImageView.ScaleType.CENTER_CROP }
        val file = text(root.context, "", 14f, t.bubbleInText, true)
        val body = text(root.context, "", 16f, t.bubbleInText)
        val time = text(root.context, "", 11f, t.subtle).apply { gravity = Gravity.END }
        val sticker = text(root.context, "", 64f, t.text)
        val stickerImg = ImageView(root.context).apply { scaleType = ImageView.ScaleType.FIT_CENTER }
        val poll = LinearLayout(root.context).apply { orientation = VERTICAL }
        var stickerPath = ""
        val day = text(root.context, "", 12f, t.bubbleInText, true).apply { gravity = Gravity.CENTER }
        var photoPath = ""

        init {
            val c = root.context
            bubble.setPadding(c.dp(10), c.dp(6), c.dp(10), c.dp(5))
            bubble.addView(sender)
            bubble.addView(fwd)
            bubble.addView(quote)
            bubble.addView(photo, LayoutParams(c.dp(260), c.dp(200)))
            bubble.addView(file)
            bubble.addView(poll)
            bubble.addView(body)
            bubble.addView(reactions)
            bubble.addView(time, LayoutParams(-1, -2))
            root.addView(bubble)
            root.addView(sticker)
            root.addView(stickerImg, FrameLayout.LayoutParams(c.dp(160), c.dp(160)))
            root.addView(day)
        }
    }

    private inner class Adapter : RecyclerView.Adapter<Holder>() {
        override fun getItemCount() = items.size
        override fun onCreateViewHolder(p: ViewGroup, v: Int): Holder {
            val r = FrameLayout(p.context)
            r.layoutParams = RecyclerView.LayoutParams(-1, -2)
            r.setPadding(p.context.dp(10), p.context.dp(2), p.context.dp(10), p.context.dp(2))
            return Holder(r)
        }

        override fun onViewRecycled(h: Holder) {
            Anim.release(h.photo)
            Anim.release(h.stickerImg)
        }

        override fun onBindViewHolder(h: Holder, i: Int) {
            val c = h.root.context
            val it = items[i]
            val m = it.msg
            if (m == null) {
                h.bubble.visibility = View.GONE
                h.sticker.visibility = View.GONE
                h.stickerImg.visibility = View.GONE
                h.day.visibility = View.VISIBLE
                h.day.text = it.day
                h.day.background = roundRect(t.bubbleIn, c.dp(12).toFloat())
                h.day.setPadding(c.dp(10), c.dp(3), c.dp(10), c.dp(3))
                (h.day.layoutParams as FrameLayout.LayoutParams).apply { gravity = Gravity.CENTER_HORIZONTAL }
                return
            }
            h.day.visibility = View.GONE
            val gravity = if (m.outgoing) Gravity.END else Gravity.START
            if (m.mediaKind == MediaKind.STICKER) {
                h.bubble.visibility = View.GONE
                val path = session.store.mediaPath(m)
                val asImage = m.anim != "tgs" && path.isNotEmpty()
                h.sticker.visibility = if (asImage) View.GONE else View.VISIBLE
                h.stickerImg.visibility = if (asImage) View.VISIBLE else View.GONE
                h.sticker.text = m.emoji
                (h.sticker.layoutParams as FrameLayout.LayoutParams).gravity = gravity
                (h.stickerImg.layoutParams as FrameLayout.LayoutParams).gravity = gravity
                if (asImage) {
                    h.stickerPath = path
                    Anim.bind(h.stickerImg, path, m.anim, 320) { h.stickerPath == path }
                    h.stickerImg.setOnClickListener { if (Anim.isVideo(m.anim)) Anim.playLoop(c, path) }
                }
                h.stickerImg.setOnLongClickListener { messageMenu(m); true }
                h.stickerImg.alpha = if (m.id in selected) 0.55f else 1f
                h.sticker.setOnLongClickListener { messageMenu(m); true }
                return
            }
            h.sticker.visibility = View.GONE
            h.stickerImg.visibility = View.GONE
            h.bubble.visibility = View.VISIBLE
            (h.bubble.layoutParams as FrameLayout.LayoutParams).apply {
                this.gravity = gravity
                leftMargin = if (m.outgoing) c.dp(48) else 0
                rightMargin = if (m.outgoing) 0 else c.dp(48)
            }
            val fg = if (m.outgoing) t.bubbleOutText else t.bubbleInText
            h.bubble.background = roundRect(if (m.outgoing) t.bubbleOut else t.bubbleIn, c.dp(14).toFloat())
            val name = session.store.userName(m.sender)
            val group = session.store.open?.let { session.store.chat(it)?.kind } != ChatKind.PRIVATE
            h.sender.visibility = if (group && !m.outgoing && name.isNotEmpty()) View.VISIBLE else View.GONE
            h.sender.text = name
            h.body.setTextColor(fg)
            h.body.visibility = if (m.text.isEmpty()) View.GONE else View.VISIBLE
            val shown = Extras.styled(m.text, m.entities, t.accent)
            val extra = StringBuilder()
            if (m.link.isNotEmpty()) extra.append("\n🔗 ").append(m.link)
            h.body.text = if (extra.isEmpty()) shown else android.text.SpannableStringBuilder(shown).append(extra)
            android.text.util.Linkify.addLinks(h.body, android.text.util.Linkify.WEB_URLS)
            h.body.setLinkTextColor(t.accent)
            val clock = Times.clock(c, m.date)
            val base = if (m.edited) c.getString(R.string.edited) + " " + clock else clock
            val stamp = if (m.deleted) "🗑 " + c.getString(R.string.deleted_mark) + "  " + base else base
            h.time.text = if (m.pending) "…" else if (m.views > 0) "👁 ${compactCount(m.views)}  $stamp" else stamp
            bindPoll(h, m)
            h.fwd.visibility = if (m.forwarded) View.VISIBLE else View.GONE
            h.fwd.text = c.getString(R.string.forwarded)
            val q = session.store.replyPreview(m)
            h.quote.visibility = if (q.isEmpty()) View.GONE else View.VISIBLE
            h.quote.text = "▎ $q"
            h.quote.setOnClickListener {
                val idx = items.indexOfFirst { it.msg?.id == m.replyTo }
                if (idx >= 0) list.scrollToPosition(idx)
            }
            h.reactions.visibility = if (m.reactions.isEmpty()) View.GONE else View.VISIBLE
            h.reactions.text = m.reactions.joinToString("  ") { (e, n) -> if (e in m.mine) "[$e $n]" else "$e $n" }
            h.bubble.setOnLongClickListener { messageMenu(m); true }
            h.bubble.setOnClickListener { if (selected.isNotEmpty()) toggleSelect(m.id) }
            h.bubble.alpha = if (m.id in selected) 0.55f else 1f

            val animPlay = m.mediaKind == MediaKind.VIDEO && m.animated && session.store.mediaPath(m).isNotEmpty()
            h.photo.visibility = if (m.mediaKind == MediaKind.PHOTO || animPlay) View.VISIBLE else View.GONE
            h.file.visibility = if (animPlay) View.GONE else if (m.mediaKind == MediaKind.VIDEO || m.mediaKind == MediaKind.FILE || m.mediaKind == MediaKind.VOICE) View.VISIBLE else View.GONE
            h.file.setTextColor(fg)
            if (m.mediaKind == MediaKind.PHOTO || animPlay) {
                val path = session.store.mediaPath(m)
                h.photoPath = path
                h.photo.setImageDrawable(null)
                h.photo.setBackgroundColor(t.hover)
                val aspect = if (m.width > 0 && m.height > 0) (m.height.toFloat() / m.width).coerceIn(0.4f, 1.6f) else 0.75f
                h.photo.layoutParams = (h.photo.layoutParams as LinearLayout.LayoutParams).apply { height = (c.dp(260) * aspect).toInt() }
                if (path.isNotEmpty()) {
                    if (animPlay) Anim.bind(h.photo, path, m.anim, 480) { h.photoPath == path }
                    else Images.load(path, 640) { b -> if (h.photoPath == path) h.photo.setImageBitmap(b) }
                }
                h.photo.setOnClickListener {
                    when {
                        path.isEmpty() -> onOpenMedia(m.fileId)
                        animPlay && Anim.isVideo(m.anim) -> Anim.playLoop(c, path)
                        else -> PhotoViewer.show(c, path)
                    }
                }
            } else if (h.file.visibility == View.VISIBLE) {
                val label = if (m.mediaKind == MediaKind.VOICE) c.getString(R.string.voice_message) else m.name.ifEmpty { c.getString(R.string.attach_file) }
                val vp = session.store.mediaPath(m)
                if (m.mediaKind == MediaKind.VOICE && vp.isNotEmpty()) {
                    h.file.text = (if (VoicePlayer.playingPath == vp) "⏸ " else "▶ ") + label
                    h.file.setOnClickListener {
                        VoicePlayer.toggle(vp) { notifyDataSetChanged() }
                        notifyDataSetChanged()
                    }
                } else {
                    h.file.text = "⬇ $label" + if (m.size > 0) "  (${fileSize(m.size)})" else ""
                    h.file.setOnClickListener { onOpenMedia(m.fileId) }
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------------

class SettingsScreen(
    ctx: Context,
    private val t: AppTheme,
    private val prefs: Prefs,
    private val onTheme: (String) -> Unit,
    private val onLang: (String) -> Unit,
    private val onClose: () -> Unit,
    private val onLogOut: () -> Unit,
    private val onPrivacy: () -> Unit,
    private val onMore: () -> Unit,
) : LinearLayout(ctx) {
    init {
        orientation = VERTICAL
        setBackgroundColor(t.bg)
        val header = LinearLayout(ctx).apply {
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(t.headerBg)
            setPadding(ctx.dp(4), ctx.dp(6), ctx.dp(12), ctx.dp(6))
        }
        header.addView(text(ctx, "←", 22f, t.subtle).apply {
            gravity = Gravity.CENTER
            setOnClickListener { onClose() }
        }, LayoutParams(ctx.dp(44), ctx.dp(44)))
        header.addView(text(ctx, ctx.getString(R.string.settings), 19f, t.text, true))
        addView(header, LayoutParams(-1, -2))

        val scroll = ScrollView(ctx)
        val col = LinearLayout(ctx).apply {
            orientation = VERTICAL
            setPadding(ctx.dp(16), ctx.dp(12), ctx.dp(16), ctx.dp(24))
        }
        col.addView(section(ctx, R.string.theme))
        for (th in Themes.all) col.addView(themeRow(ctx, th))
        col.addView(section(ctx, R.string.language))
        val langs = LinearLayout(ctx)
        langs.addView(langButton(ctx, "English", "en"), LayoutParams(0, ctx.dp(44), 1f))
        langs.addView(langButton(ctx, "বাংলা", "bn"), LayoutParams(0, ctx.dp(44), 1f).apply { leftMargin = ctx.dp(8) })
        col.addView(langs)
        col.addView(toggle(ctx, R.string.notifications, prefs.notifications) { prefs.notifications = it })
        col.addView(toggle(ctx, R.string.enter_to_send, prefs.enterToSend) { prefs.enterToSend = it })
        col.addView(toggle(ctx, R.string.read_receipts, prefs.readReceipts) { prefs.readReceipts = it })
        col.addView(toggle(ctx, R.string.background_service, prefs.background) { prefs.background = it; BackgroundService.sync(ctx, it) })
        col.addView(text(ctx, ctx.getString(R.string.background_note), 12f, t.subtle))
        col.addView(
            primaryButton(ctx, t, ctx.getString(R.string.privacy_security), flat = true) { onPrivacy() },
            LayoutParams(-1, ctx.dp(48)).apply { topMargin = ctx.dp(8) },
        )
        col.addView(
            primaryButton(ctx, t, ctx.getString(R.string.more_settings), flat = true) { onMore() },
            LayoutParams(-1, ctx.dp(48)).apply { topMargin = ctx.dp(8) },
        )
        col.addView(
            primaryButton(ctx, t, ctx.getString(R.string.log_out), flat = true) { onLogOut() }.apply { setTextColor(t.danger) },
            LayoutParams(-1, ctx.dp(48)).apply { topMargin = ctx.dp(16) },
        )
        scroll.addView(col)
        addView(scroll, LayoutParams(-1, 0, 1f))
    }

    private fun section(ctx: Context, res: Int) =
        text(ctx, ctx.getString(res), 13f, t.accent, true).apply { setPadding(0, ctx.dp(16), 0, ctx.dp(6)) }

    private fun themeRow(ctx: Context, th: AppTheme): View {
        val row = LinearLayout(ctx).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(ctx.dp(8), 0, ctx.dp(8), 0)
            background = if (th.id == prefs.theme) roundRect(t.selBg, ctx.dp(10).toFloat()) else null
            setOnClickListener { onTheme(th.id) }
        }
        val dot = View(ctx).apply {
            background = GradientDrawableTwoTone.make(th.bg, th.accent, ctx.dp(28))
        }
        row.addView(dot, LayoutParams(ctx.dp(28), ctx.dp(28)))
        row.addView(
            text(ctx, th.name, 16f, if (th.id == prefs.theme) t.selText else t.text),
            LayoutParams(-2, -2).apply { leftMargin = ctx.dp(12) },
        )
        row.layoutParams = LayoutParams(-1, ctx.dp(48))
        return row
    }

    private fun langButton(ctx: Context, label: String, code: String): View {
        val active = (prefs.lang.ifEmpty { java.util.Locale.getDefault().language }) == code
        return primaryButton(ctx, t, label, flat = !active) { onLang(code) }
    }

    private fun toggle(ctx: Context, res: Int, on: Boolean, change: (Boolean) -> Unit): View {
        val row = LinearLayout(ctx).apply { gravity = Gravity.CENTER_VERTICAL }
        row.addView(text(ctx, ctx.getString(res), 16f, t.text), LayoutParams(0, -2, 1f))
        row.addView(Switch(ctx).apply {
            isChecked = on
            setOnCheckedChangeListener { _, v -> change(v) }
        })
        row.layoutParams = LayoutParams(-1, ctx.dp(52))
        return row
    }
}

/** Round swatch: background colour on the left half, accent on the right. */
object GradientDrawableTwoTone {
    fun make(left: Int, right: Int, size: Int): android.graphics.drawable.Drawable =
        object : android.graphics.drawable.Drawable() {
            private val p = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
            override fun draw(c: android.graphics.Canvas) {
                val r = bounds.width() / 2f
                val cx = bounds.exactCenterX()
                val cy = bounds.exactCenterY()
                p.color = left
                c.drawArc(cx - r, cy - r, cx + r, cy + r, 90f, 180f, true, p)
                p.color = right
                c.drawArc(cx - r, cy - r, cx + r, cy + r, -90f, 180f, true, p)
                p.style = android.graphics.Paint.Style.STROKE
                p.color = Color.argb(60, 128, 128, 128)
                c.drawCircle(cx, cy, r - 0.5f, p)
                p.style = android.graphics.Paint.Style.FILL
            }
            override fun setAlpha(a: Int) { p.alpha = a }
            override fun setColorFilter(f: android.graphics.ColorFilter?) { p.colorFilter = f }
            @Deprecated("Deprecated in Java")
            override fun getOpacity() = android.graphics.PixelFormat.TRANSLUCENT
            override fun getIntrinsicWidth() = size
            override fun getIntrinsicHeight() = size
        }
}
