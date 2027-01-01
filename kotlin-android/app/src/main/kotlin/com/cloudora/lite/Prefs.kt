package com.cloudora.lite

import android.content.Context
import android.content.res.Configuration
import java.util.Locale

/** Small persisted preferences (same keys as the Windows client's settings.ini). */
class Prefs(ctx: Context) {
    private val sp = ctx.applicationContext.getSharedPreferences("settings", Context.MODE_PRIVATE)

    var theme: String
        get() = sp.getString("theme", "day") ?: "day"
        set(v) = sp.edit().putString("theme", v).apply()

    /** "" follows the system language. */
    var lang: String
        get() = sp.getString("lang", "") ?: ""
        set(v) = sp.edit().putString("lang", v).apply()

    var notifications: Boolean
        get() = sp.getBoolean("notifications", true)
        set(v) = sp.edit().putBoolean("notifications", v).apply()

    var enterToSend: Boolean
        get() = sp.getBoolean("enter_to_send", true)
        set(v) = sp.edit().putBoolean("enter_to_send", v).apply()

    var readReceipts: Boolean
        get() = sp.getBoolean("read_receipts", true)
        set(v) = sp.edit().putBoolean("read_receipts", v).apply()

    var background: Boolean
        get() = sp.getBoolean("background", false)
        set(v) = sp.edit().putBoolean("background", v).apply()

    /** Own accent colour (ARGB), 0 = the theme's own. */
    var accent: Int
        get() = sp.getInt("accent", 0)
        set(v) = sp.edit().putInt("accent", v).apply()

    /** Active account (0 = main); each account has its own TDLib folder and only one runs at a time. */
    var account: Int
        get() = sp.getInt("account", 0)
        set(v) = sp.edit().putInt("account", v).apply()

    /** "id|label" lines; account 0 is implicit. */
    var accountList: List<Pair<Int, String>>
        get() = (sp.getString("accounts", "") ?: "").lines().mapNotNull {
            val p = it.split('|', limit = 2)
            val id = p[0].toIntOrNull()
            if (p.size == 2 && id != null && id != 0) id to p[1] else null
        }
        set(v) = sp.edit().putString("accounts", v.joinToString("\n") { "${it.first}|${it.second.replace('\n', ' ').replace('|', ' ')}" }).apply()

    var dataSaver: Boolean
        get() = sp.getBoolean("data_saver", false)
        set(v) = sp.edit().putBoolean("data_saver", v).apply()

    var hideStories: Boolean
        get() = sp.getBoolean("hide_stories", false)
        set(v) = sp.edit().putBoolean("hide_stories", v).apply()

    var biometric: Boolean
        get() = sp.getBoolean("biometric", false)
        set(v) = sp.edit().putBoolean("biometric", v).apply()

    var muteWords: String
        get() = sp.getString("mute_words", "") ?: ""
        set(v) = sp.edit().putString("mute_words", v).apply()

    /** Quick replies, one per line. */
    var quickReplies: List<String>
        get() = (sp.getString("quick_replies", "") ?: "").split('\n').filter { it.isNotBlank() }
        set(v) = sp.edit().putString("quick_replies", v.joinToString("\n")).apply()

    var lockSalt: String
        get() = sp.getString("lock_salt", "") ?: ""
        set(v) = sp.edit().putString("lock_salt", v).apply()

    var lockHash: String
        get() = sp.getString("lock_hash", "") ?: ""
        set(v) = sp.edit().putString("lock_hash", v).apply()

    var checkUpdates: Boolean
        get() = sp.getBoolean("check_updates", true)
        set(v) = sp.edit().putBoolean("check_updates", v).apply()

    /** True when [word] list matches [text] (case-insensitive, comma separated list). */
    fun muted(text: String): Boolean {
        val low = text.lowercase()
        return muteWords.split(',').map { it.trim().lowercase() }.any { it.isNotEmpty() && low.contains(it) }
    }

    companion object {
        /** Wraps [base] so resources use the language chosen in settings. */
        fun localized(base: Context): Context {
            val lang = Prefs(base).lang
            if (lang.isEmpty()) return base
            val cfg = Configuration(base.resources.configuration)
            cfg.setLocale(Locale(lang))
            return base.createConfigurationContext(cfg)
        }
    }
}
