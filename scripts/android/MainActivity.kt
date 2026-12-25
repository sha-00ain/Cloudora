package com.cloudora.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/**
 * Receives files from the Android share sheet (ACTION_SEND / ACTION_SEND_MULTIPLE).
 *
 * Each shared item is copied into the app cache (off the main thread) and the
 * resulting plain file paths are handed to Dart over the "cloudora/share"
 * channel. Dart then uploads them like any other local file.
 * Installed by scripts/ci/generate_platforms.sh (replaces the generated file).
 */
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var dartReady = false
    private val pending = mutableListOf<String>()
    private var mediaResult: MethodChannel.Result? = null
    private val mediaRequestCode = 4711
    private var screenResult: MethodChannel.Result? = null
    private var screenChannel: MethodChannel? = null
    private val screenRequestCode = 4713

    private fun mediaPermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= 33) {
            arrayOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO)
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }

    private fun hasMediaAccess(): Boolean =
        mediaPermissions().all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == mediaRequestCode) {
            mediaResult?.success(grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED })
            mediaResult = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cloudora/share")
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> {
                    dartReady = true
                    val list = ArrayList(pending)
                    pending.clear()
                    result.success(list)
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
        // Auto-backup: permission to read photos and videos (lib/data/io/platform_backup.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cloudora/backup")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestMediaAccess" -> {
                        if (hasMediaAccess()) {
                            result.success(true)
                        } else if (mediaResult != null) {
                            result.success(false)
                        } else {
                            mediaResult = result
                            requestPermissions(mediaPermissions(), mediaRequestCode)
                        }
                    }
                    "keepAlive" -> {
                        if (call.argument<Boolean>("on") == true) {
                            val intent = Intent(this, BackupService::class.java)
                                .putExtra(BackupService.EXTRA_TITLE, call.argument<String>("title") ?: "Backup")
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                        } else {
                            startService(Intent(this, BackupService::class.java).setAction(BackupService.ACTION_STOP))
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        // Screenshot block (lib/data/io/screen_protection.dart): FLAG_SECURE on our own window.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cloudora/window")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        val secure = call.argument<Boolean>("secure") ?: false
                        runOnUiThread {
                            if (secure) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        // Message and call notifications (lib/data/io/system_notifier.dart), shown while the
        // process is alive (app in the background, or kept connected by the foreground service).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cloudora/notify")
            .setMethodCallHandler { call, result ->
                val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                when (call.method) {
                    "permission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4717)
                        }
                        result.success(true)
                    }
                    "show" -> {
                        val calls = call.argument<String>("channel") == "calls"
                        val channelId = if (calls) "cloudora_calls" else "cloudora_messages"
                        if (Build.VERSION.SDK_INT >= 26) {
                            nm.createNotificationChannel(
                                NotificationChannel(
                                    channelId,
                                    if (calls) "Calls" else "Messages",
                                    NotificationManager.IMPORTANCE_HIGH
                                )
                            )
                        }
                        val open = packageManager.getLaunchIntentForPackage(packageName) ?: Intent()
                        val tap = PendingIntent.getActivity(
                            this, 0, open,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        val builder = if (Build.VERSION.SDK_INT >= 26) {
                            android.app.Notification.Builder(this, channelId)
                        } else {
                            @Suppress("DEPRECATION") android.app.Notification.Builder(this)
                        }
                        val n = builder
                            .setSmallIcon(applicationInfo.icon)
                            .setContentTitle(call.argument<String>("title") ?: "")
                            .setContentText(call.argument<String>("body") ?: "")
                            .setStyle(android.app.Notification.BigTextStyle().bigText(call.argument<String>("body") ?: ""))
                            .setContentIntent(tap)
                            .setAutoCancel(true)
                            .build()
                        try {
                            nm.notify(call.argument<Int>("id") ?: 0, n)
                            result.success(true)
                        } catch (e: SecurityException) {
                            result.success(false)
                        }
                    }
                    "cancel" -> {
                        nm.cancel(call.argument<Int>("id") ?: 0)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        // Alternative launcher icons (lib/data/io/app_icon.dart): one activity-alias per icon,
        // exactly one enabled. The aliases are declared by scripts/ci/generate_platforms.sh.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cloudora/icon")
            .setMethodCallHandler { call, result ->
                val names = listOf("Default", "Aurora", "Midnight", "Sunset", "Mono", "Neon", "Gold", "Plus", "Forest")
                when (call.method) {
                    "get" -> {
                        val current = names.firstOrNull {
                            val state = packageManager.getComponentEnabledSetting(
                                android.content.ComponentName(this, "com.cloudora.app.Icon$it"))
                            state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                                (it == "Default" && state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT)
                        }
                        result.success((current ?: "Default").lowercase())
                    }
                    "set" -> {
                        val wanted = (call.argument<String>("name") ?: "default").lowercase()
                        for (n in names) {
                            val on = n.lowercase() == wanted
                            packageManager.setComponentEnabledSetting(
                                android.content.ComponentName(this, "com.cloudora.app.Icon$n"),
                                if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                                PackageManager.DONT_KILL_APP)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        // Screen sharing in group calls (lib/data/io/screen_capture.dart).
        val screen = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cloudora/screen")
        screenChannel = screen
        screen.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    if (screenResult != null) {
                        result.success(false)
                    } else {
                        screenResult = result
                        val manager = getSystemService(MEDIA_PROJECTION_SERVICE) as android.media.projection.MediaProjectionManager
                        @Suppress("DEPRECATION")
                        startActivityForResult(manager.createScreenCaptureIntent(), screenRequestCode)
                    }
                }
                "stop" -> {
                    startService(Intent(this, ScreenShareService::class.java).setAction(ScreenShareService.ACTION_STOP))
                    ScreenShareService.onFrame = null
                    ScreenShareService.onStopped = null
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        // Voice calls (lib/data/io/call_platform.dart): foreground service and audio route.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cloudora/call")
            .setMethodCallHandler { call, result ->
                val audio = getSystemService(AUDIO_SERVICE) as AudioManager
                when (call.method) {
                    "begin" -> {
                        val intent = Intent(this, CallService::class.java)
                            .putExtra(CallService.EXTRA_TITLE, call.argument<String>("title") ?: "Call")
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                        audio.mode = AudioManager.MODE_IN_COMMUNICATION
                        result.success(true)
                    }
                    "end" -> {
                        startService(Intent(this, CallService::class.java).setAction(CallService.ACTION_STOP))
                        audio.isSpeakerphoneOn = false
                        audio.mode = AudioManager.MODE_NORMAL
                        result.success(true)
                    }
                    "setSpeaker" -> {
                        audio.isSpeakerphoneOn = call.argument<Boolean>("on") ?: false
                        result.success(true)
                    }
                    "requestNotifications" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4712)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        handleShare(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != screenRequestCode) return
        val pending = screenResult
        screenResult = null
        if (resultCode != android.app.Activity.RESULT_OK || data == null) {
            pending?.success(false)
            return
        }
        ScreenShareService.onFrame = { bytes, w, h, stride ->
            runOnUiThread {
                screenChannel?.invokeMethod(
                    "frame",
                    mapOf("bytes" to bytes, "width" to w, "height" to h, "stride" to stride)
                )
            }
        }
        ScreenShareService.onStopped = {
            runOnUiThread { screenChannel?.invokeMethod("stopped", null) }
        }
        val intent = Intent(this, ScreenShareService::class.java)
            .putExtra(ScreenShareService.EXTRA_CODE, resultCode)
            .putExtra(ScreenShareService.EXTRA_DATA, data)
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
        pending?.success(true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShare(intent)
    }

    private fun handleShare(intent: Intent?) {
        if (intent == null) return
        if (intent.action != Intent.ACTION_SEND && intent.action != Intent.ACTION_SEND_MULTIPLE) return
        val uris = collectUris(intent)
        if (uris.isEmpty()) return
        Thread {
            val paths = ArrayList<String>()
            val batch = File(cacheDir, "shared/" + System.currentTimeMillis())
            for ((index, uri) in uris.withIndex()) {
                val copied = copyToCache(uri, File(batch, index.toString()))
                if (copied != null) paths.add(copied.absolutePath)
            }
            pruneOldShares()
            runOnUiThread {
                if (paths.isEmpty()) return@runOnUiThread
                if (dartReady) {
                    channel?.invokeMethod("shared", paths)
                } else {
                    pending.addAll(paths)
                }
            }
        }.start()
    }

    private fun collectUris(intent: Intent): List<Uri> {
        val result = ArrayList<Uri>()
        val clip: ClipData? = intent.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let { result.add(it) }
            }
        }
        if (result.isEmpty()) {
            @Suppress("DEPRECATION")
            val single: Uri? = intent.getParcelableExtra(Intent.EXTRA_STREAM)
            if (single != null) result.add(single)
        }
        return result
    }

    private fun displayName(uri: Uri): String {
        var name: String? = null
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) name = c.getString(0)
            }
        } catch (e: Exception) {
            // fall through to the fallback name
        }
        val raw = name ?: uri.lastPathSegment ?: "shared-file"
        val cleaned = raw.replace(Regex("[\\\\/:*?\"<>|\\u0000-\\u001f]"), "_").trim()
        return if (cleaned.isEmpty()) "shared-file" else cleaned
    }

    private fun copyToCache(uri: Uri, dir: File): File? {
        return try {
            dir.mkdirs()
            val target = File(dir, displayName(uri))
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(target).use { output -> input.copyTo(output) }
            } ?: return null
            if (target.length() == 0L) null else target
        } catch (e: Exception) {
            null
        }
    }

    /** Removes shared copies older than three days. */
    private fun pruneOldShares() {
        try {
            val root = File(cacheDir, "shared")
            val limit = System.currentTimeMillis() - 3L * 24 * 60 * 60 * 1000
            root.listFiles()?.forEach { if (it.lastModified() < limit) it.deleteRecursively() }
        } catch (e: Exception) {
            // best effort
        }
    }
}
