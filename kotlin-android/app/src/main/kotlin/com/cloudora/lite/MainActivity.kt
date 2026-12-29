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
    private var notifId = 1000

    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(Prefs.localized(base))
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = Prefs(this)
        theme = Themes.find(prefs.theme)
        root = FrameLayout(this)
        setContentView(root)
        applyTheme()
        if (BuildConfig.API_ID == 0L || BuildConfig.API_HASH.isEmpty()) {
            Toast.makeText(this, R.string.err_no_creds, Toast.LENGTH_LONG).show()
            return
        }
        // One TDLib client per process: survives activity re-creation (language change, rotation).
        session = shared?.also { it.listener = this } ?: Session(applicationContext, this).also { shared = it }
        createChannel()
        if (Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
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
        theme = Themes.find(prefs.theme)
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
            is AuthState.Ready -> showMain()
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
    ).also { chat = it }

    private fun openChat(id: Long) {
        chat?.resetForNewChat()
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
        )
        settings = s
        setScreen(s)
    }

    private fun recreateKeepingSettings() {
        theme = Themes.find(prefs.theme)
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
        session.store.open?.let { session.markRead(it) }
    }

    override fun onError(messageRes: Int) {
        auth?.error(messageRes)
        Toast.makeText(this, messageRes, Toast.LENGTH_SHORT).show()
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
        }
        startActivityForResult(i, code)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data ?: return
        val chatId = session.store.open ?: return
        if (resultCode != RESULT_OK) return
        // Copy to the cache on a worker thread: TDLib needs a real file path.
        thread {
            val f = copyToCache(uri) ?: return@thread
            runOnUiThread {
                if (requestCode == REQ_PHOTO) session.sendPhoto(chatId, f.absolutePath) else session.sendFile(chatId, f.absolutePath)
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

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel("messages", getString(R.string.notifications), NotificationManager.IMPORTANCE_HIGH)
            getSystemService(NotificationManager::class.java).createNotificationChannel(ch)
        }
    }

    override fun onNotify(title: String, body: String) {
        if (!prefs.notifications) return
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED
        ) return
        val pi = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(this, "messages")
        else @Suppress("DEPRECATION") android.app.Notification.Builder(this)
        val n = b.setSmallIcon(android.R.drawable.stat_notify_chat)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        getSystemService(NotificationManager::class.java).notify(notifId++, n)
    }

    companion object {
        private var shared: Session? = null
        private const val REQ_PHOTO = 11
        private const val REQ_FILE = 12
    }
}
