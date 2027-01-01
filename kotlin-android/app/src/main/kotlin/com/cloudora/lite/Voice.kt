package com.cloudora.lite

import android.content.Context
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import java.io.File

/** Plays one voice note at a time (Android decodes OGG/Opus natively). */
object VoicePlayer {
    private var player: MediaPlayer? = null
    var playingPath: String = ""
        private set

    /** Starts [path], or stops it when it is already playing. Returns true when playing. */
    fun toggle(path: String, onDone: () -> Unit): Boolean {
        if (playingPath == path) {
            stop()
            onDone()
            return false
        }
        stop()
        return try {
            player = MediaPlayer().apply {
                setDataSource(path)
                setOnCompletionListener { stop(); onDone() }
                prepare()
                start()
            }
            playingPath = path
            true
        } catch (_: Exception) {
            stop()
            false
        }
    }

    fun stop() {
        try {
            player?.release()
        } catch (_: Exception) {
        }
        player = null
        playingPath = ""
    }
}

/** Records OGG/Opus (Android 10+), the format Telegram expects for voice notes. */
class VoiceRecorder(private val ctx: Context) {
    private var rec: MediaRecorder? = null
    private var file: File? = null
    private var startedAt = 0L

    /** Needs API 29 for OGG/Opus; older phones cannot record voice notes. */
    val supported: Boolean get() = Build.VERSION.SDK_INT >= 29

    fun start(): Boolean {
        if (!supported) return false
        val f = File(ctx.cacheDir, "voice_${System.currentTimeMillis()}.ogg")
        return try {
            @Suppress("DEPRECATION")
            val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(ctx) else MediaRecorder()
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.OGG)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.OPUS)
            r.setAudioSamplingRate(48000)
            r.setAudioEncodingBitRate(32000)
            r.setOutputFile(f.absolutePath)
            r.prepare()
            r.start()
            rec = r
            file = f
            startedAt = System.currentTimeMillis()
            true
        } catch (_: Exception) {
            cancel()
            false
        }
    }

    /** Stops and returns (file, seconds), or null when the note was too short or failed. */
    fun finish(): Pair<File, Int>? {
        val r = rec ?: return null
        val f = file
        val secs = ((System.currentTimeMillis() - startedAt) / 1000).toInt()
        rec = null
        file = null
        return try {
            r.stop()
            r.release()
            if (f != null && secs >= 1) f to secs else { f?.delete(); null }
        } catch (_: Exception) {
            f?.delete()
            null
        }
    }

    fun cancel() {
        try {
            rec?.release()
        } catch (_: Exception) {
        }
        rec = null
        file?.delete()
        file = null
    }
}
