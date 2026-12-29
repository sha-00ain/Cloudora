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
