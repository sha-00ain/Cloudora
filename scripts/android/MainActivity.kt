package com.cloudora.app

import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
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
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var dartReady = false
    private val pending = mutableListOf<String>()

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
        handleShare(intent)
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
