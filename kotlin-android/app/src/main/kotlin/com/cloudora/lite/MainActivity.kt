package com.cloudora.lite

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.widget.FrameLayout
import android.widget.Toast
import androidx.core.content.FileProvider
import java.io.File
import kotlin.concurrent.thread

class MainActivity : Activity(), SessionListener {
    private lateinit var prefs: Prefs
    private lateinit var theme: AppTheme
    private lateinit var root: FrameLayout
    private lateinit var session: Session

    private var auth: AuthScreen? = null
    private var chats: ChatsScreen? = null
    private var chat: ChatScreen? = null
    private var settings: SettingsScreen? = null
    private lateinit var notifier: Notifier

    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(Prefs.localized(base))
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = Prefs(this)
        val old = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { th, e ->
            try { java.io.File(filesDir, "crash.log").appendText("${java.util.Date()} ${th.name}\n${e.stackTraceToString()}\n") } catch (_: Exception) {}
            old?.uncaughtException(th, e)
        }
        theme = Extras.currentTheme(prefs)
        root = FrameLayout(this)
        setContentView(root)
        applyTheme()
        if (BuildConfig.API_ID == 0L || BuildConfig.API_HASH.isEmpty()) {
            Toast.makeText(this, R.string.err_no_creds, Toast.LENGTH_LONG).show()
            return
        }
        // One TDLib client per process: survives activity re-creation (language change, rotation).
        session = SessionHolder.obtain(this, this)
        session.store.dataSaver = prefs.dataSaver
        Extras.hook(this, session)
        notifier = Notifier(applicationContext).also { it.createChannels() }
        BackgroundService.sync(this, prefs.background)
        if (Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        takeShare(intent)
        showForState()
    }

    // ---- theme, insets ------------------------------------------------------------------

    private fun applyTheme() {
        root.setBackgroundColor(theme.bg)
        window.statusBarColor = theme.headerBg
        window.navigationBarColor = theme.headerBg
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = if (theme.dark) 0 else
            View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or (if (Build.VERSION.SDK_INT >= 26) View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR else 0)
        // Edge-to-edge is enforced on recent Android: keep content out of the system bars and above the keyboard.
        root.setOnApplyWindowInsetsListener { v, insets ->
            if (Build.VERSION.SDK_INT >= 30) {
                val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.ime())
                v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            } else {
                @Suppress("DEPRECATION")
                v.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop, insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
            }
            insets
        }
        root.requestApplyInsets()
    }

    private fun setScreen(v: View) {
        if (root.childCount == 1 && root.getChildAt(0) === v) return
        root.removeAllViews()
        root.addView(v, ViewGroup.LayoutParams(-1, -1))
    }

    private fun recreateUi() {
        // Rebuild every screen with the new theme/language.
        auth = null
        chats = null
        chat = null
        settings = null
        theme = Extras.currentTheme(prefs)
        applyTheme()
        showForState()
    }

    // ---- SessionListener ------------------------------------------------------------------

    private fun showForState() {
        when (val a = session.auth) {
            is AuthState.WaitPhone -> authScreen().show(R.string.phone_title, getString(R.string.phone_sub), R.string.phone_hint, R.string.next, false) { session.submitPhone(it) }
            is AuthState.WaitCode -> authScreen().show(R.string.code_title, getString(R.string.code_sub, a.phone), R.string.code_hint, R.string.sign_in, false) { session.submitCode(it) }
            is AuthState.WaitPassword -> authScreen().show(
                R.string.password_title,
                if (a.hint.isEmpty()) "" else getString(R.string.hint_prefix, a.hint),
                R.string.password_hint, R.string.sign_in, true,
            ) { session.submitPassword(it) }
            is AuthState.Ready -> { showMain(); offerShare() }
            is AuthState.NoAccount -> Toast.makeText(this, R.string.no_account, Toast.LENGTH_LONG).show()
            is AuthState.Unsupported -> Toast.makeText(this, R.string.unsupported_login, Toast.LENGTH_LONG).show()
            else -> Unit
        }
    }

    private fun authScreen(): AuthScreen {
        val s = auth ?: AuthScreen(this, theme).also { auth = it }
        setScreen(s)
        return s
    }

    override fun onAuth(state: AuthState) = showForState()

    private fun showMain() {
        when {
            settings != null -> setScreen(settings!!)
            session.store.open != null -> setScreen(chatScreen())
            else -> setScreen(chatsScreen())
        }
    }

    private fun chatsScreen(): ChatsScreen = chats ?: ChatsScreen(this, theme, session, ::openChat, ::openSettings).also { chats = it }

    private fun chatScreen(): ChatScreen = chat ?: ChatScreen(
        this, theme, session, prefs,
        onBack = ::closeChat,
        onPickPhoto = { pick("image/*", REQ_PHOTO) },
        onPickFile = { pick("*/*", REQ_FILE) },
        onOpenMedia = { session.openMedia(it) },
        onRequestMic = { requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 2) },
    ).also { chat = it }

    private fun openChat(id: Long) {
        chat?.resetForNewChat(id)
        session.openChat(id)
        setScreen(chatScreen())
        chat?.refresh()
    }

    private fun closeChat() {
        session.closeChat()
        setScreen(chatsScreen())
        chats?.refresh()
    }

    private fun openSettings() {
        val s = SettingsScreen(
            this, theme, prefs,
            onTheme = { prefs.theme = it; recreateKeepingSettings() },
            onLang = { prefs.lang = it; recreate() },
            onClose = { closeSettings() },
            onLogOut = { closeSettings(); session.logOut() },
            onPrivacy = { Privacy.show(this, session) },
            onMore = { Extras.moreSettings(this, session, prefs, ::openChat, ::recreateKeepingSettings, { pick("image/*", REQ_PROFILE) }) { } },
        )
        settings = s
        setScreen(s)
    }

    private fun recreateKeepingSettings() {
        theme = Extras.currentTheme(prefs)
        applyTheme()
        auth = null
        chats = null
        chat = null
        openSettings()
    }

    private fun closeSettings() {
        settings = null
        showMain()
    }

    override fun onChats() {
        chats?.refresh()
    }

    override fun onMessages() {
        chat?.refresh()
        if (prefs.readReceipts) session.store.open?.let { session.markRead(it) }
    }

    override fun onError(messageRes: Int) {
        auth?.error(messageRes)
        Toast.makeText(this, messageRes, Toast.LENGTH_SHORT).show()
    }

    private var unlocked = false
    private var pendingShare: String? = null
    private var pendingImage: Uri? = null

    override fun onStart() {
        super.onStart()
        if (!::prefs.isInitialized || prefs.lockHash.isEmpty() || unlocked) return
        root.visibility = android.view.View.INVISIBLE
        Extras.unlock(this, prefs, { unlocked = true; root.visibility = android.view.View.VISIBLE }, { finish() })
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) unlocked = false
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        takeShare(intent)
    }

    /** Text shared from another app: pick a chat, then send it. */
    private fun takeShare(intent: android.content.Intent?) {
        if (intent?.action != android.content.Intent.ACTION_SEND) return
        if (intent.type?.startsWith("image/") == true) {
            @Suppress("DEPRECATION")
            val uri = intent.getParcelableExtra<Uri>(android.content.Intent.EXTRA_STREAM) ?: return
            intent.action = null
            pendingImage = uri
            offerShare()
            return
        }
        val t = intent.getStringExtra(android.content.Intent.EXTRA_TEXT) ?: return
        intent.action = null
        pendingShare = t
        offerShare()
    }

    private fun offerShare() {
        val t = pendingShare
        val img = pendingImage
        if (t == null && img == null) return
        if (session.auth !is AuthState.Ready) return
        pendingShare = null
        pendingImage = null
        val list = session.store.chatList().take(40)
        android.app.AlertDialog.Builder(this).setTitle(R.string.forward_to)
            .setItems(list.map { it.title }.toTypedArray()) { _, i ->
                val id = list[i].id
                if (t != null) session.sendText(id, t)
                if (img != null) thread {
                    val f = copyToCache(img)?.absolutePath
                    if (f != null) runOnUiThread { session.sendPhoto(id, f) }
                }
                openChat(id)
            }
            .setNegativeButton(android.R.string.cancel, null).show()
    }

    override fun onBackPressed() {
        if (!::session.isInitialized) {
            super.onBackPressed()
            return
        }
        when {
            settings != null -> closeSettings()
            session.store.open != null -> closeChat()
            else -> super.onBackPressed()
        }
    }

    // ---- attachments ------------------------------------------------------------------------

    private fun pick(mime: String, code: Int) {
        val i = Intent(Intent.ACTION_GET_CONTENT).apply {
            type = mime
            addCategory(Intent.CATEGORY_OPENABLE)
            if (code == REQ_PHOTO) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        startActivityForResult(i, code)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (resultCode != RESULT_OK || data == null) return
        val uris = ArrayList<Uri>()
        data.clipData?.let { cd -> for (i in 0 until cd.itemCount) uris.add(cd.getItemAt(i).uri) }
        if (uris.isEmpty()) data.data?.let { uris.add(it) }
        if (uris.isEmpty()) return
        val chatId = session.store.open ?: 0L
        if (requestCode != REQ_PROFILE && chatId == 0L) return
        // Copy to the cache on a worker thread: TDLib needs a real file path.
        thread {
            val files = uris.mapNotNull { copyToCache(it) }.map { it.absolutePath }
            if (files.isEmpty()) return@thread
            runOnUiThread {
                when (requestCode) {
                    REQ_PROFILE -> session.setProfilePhoto(files[0])
                    REQ_PHOTO -> session.sendAlbum(chatId, files)
                    else -> session.sendFile(chatId, files[0])
                }
            }
        }
    }

    private fun copyToCache(uri: Uri): File? = try {
        var name = "upload"
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) name = it.getString(0) ?: name
        }
        val dir = File(cacheDir, "uploads").apply { mkdirs() }
        val out = File(dir, "${System.currentTimeMillis()}_${name.replace('/', '_')}")
        contentResolver.openInputStream(uri)?.use { i -> out.outputStream().use { o -> i.copyTo(o) } }
        out
    } catch (_: Exception) {
        null
    }

    override fun onOpenPath(path: String) {
        try {
            val file = File(path)
            val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
            val mime = android.webkit.MimeTypeMap.getSingleton()
                .getMimeTypeFromExtension(file.extension.lowercase()) ?: "*/*"
            startActivity(
                Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
            )
        } catch (_: Exception) {
            Toast.makeText(this, R.string.err_generic, Toast.LENGTH_SHORT).show()
        }
    }

    // ---- notifications (while the app is running) ---------------------------------------------

    override fun onDestroy() {
        // Hand the shared client to the background listener so notifications keep working.
        if (isFinishing && ::session.isInitialized) session.listener = BackgroundListener(applicationContext)
        super.onDestroy()
    }

    override fun onNotify(title: String, body: String) = notifier.message(title, body)

    companion object {
        private const val REQ_PHOTO = 11
        private const val REQ_FILE = 12
        private const val REQ_PROFILE = 13
    }
}
