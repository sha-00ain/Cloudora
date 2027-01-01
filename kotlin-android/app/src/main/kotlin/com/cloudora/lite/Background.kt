package com.cloudora.lite

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/** One TDLib client per process; it outlives the activity (rotation, language change, background). */
object SessionHolder {
    @Volatile
    var session: Session? = null

    fun obtain(ctx: Context, listener: SessionListener): Session =
        session?.also { it.listener = listener } ?: Session(ctx.applicationContext, listener).also { session = it }
}

/** Posts message notifications; used by the activity and by the background listener. */
class Notifier(private val ctx: Context) {
    private var next = 1000

    fun createChannels() {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = ctx.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(
                NotificationChannel("messages", ctx.getString(R.string.notifications), NotificationManager.IMPORTANCE_HIGH),
            )
            nm.createNotificationChannel(
                NotificationChannel("background", ctx.getString(R.string.background_service), NotificationManager.IMPORTANCE_MIN),
            )
        }
    }

    fun message(title: String, body: String) {
        val pr = Prefs(ctx)
        if (!pr.notifications || pr.muted(title + " " + body)) return
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val pi = PendingIntent.getActivity(ctx, 0, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val n = builder("messages").setSmallIcon(android.R.drawable.stat_notify_chat)
            .setContentTitle(title).setContentText(body).setAutoCancel(true).setContentIntent(pi).build()
        ctx.getSystemService(NotificationManager::class.java).notify(next++, n)
    }

    fun builder(channel: String): Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, channel)
        else @Suppress("DEPRECATION") Notification.Builder(ctx)
}

/** Listener used while no activity is showing: only message notifications matter. */
class BackgroundListener(ctx: Context) : SessionListener {
    private val notifier = Notifier(ctx.applicationContext)
    override fun onAuth(state: AuthState) = Unit
    override fun onChats() = Unit
    override fun onMessages() = Unit
    override fun onError(messageRes: Int) = Unit
    override fun onNotify(title: String, body: String) = notifier.message(title, body)
    override fun onOpenPath(path: String) = Unit
}

/**
 * Optional foreground service (Settings > Keep running in background). It only keeps the process,
 * and with it the TDLib connection, alive; the permanent notification is required by Android.
 */
class BackgroundService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notifier = Notifier(this)
        notifier.createChannels()
        val pi = PendingIntent.getActivity(this, 1, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val n = notifier.builder("background").setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentTitle(getString(R.string.app_name)).setContentText(getString(R.string.background_service))
            .setOngoing(true).setContentIntent(pi).build()
        if (Build.VERSION.SDK_INT >= 34) startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE) else startForeground(1, n)
        if (BuildConfig.API_ID != 0L && SessionHolder.session == null) SessionHolder.obtain(this, BackgroundListener(this))
        return START_STICKY
    }

    companion object {
        fun sync(ctx: Context, on: Boolean) {
            val i = Intent(ctx, BackgroundService::class.java)
            if (on) {
                if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
            } else {
                ctx.stopService(i)
            }
        }
    }
}
