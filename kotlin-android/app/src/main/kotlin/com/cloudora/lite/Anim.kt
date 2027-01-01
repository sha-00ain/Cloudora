package com.cloudora.lite

import android.app.Dialog
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.drawable.AnimatedImageDrawable
import android.graphics.ImageDecoder
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.VideoView
import java.io.File
import java.util.concurrent.Executors

/**
 * Animated stickers and GIFs with the operating system's own decoders (no extra library):
 *  - GIF / animated WebP: [ImageDecoder] + [AnimatedImageDrawable] (Android 9+; older phones see the first frame)
 *  - MP4 / WebM (GIF animations, video stickers): [MediaMetadataRetriever] thumbnail, tap = looping [VideoView]
 *  - TGS (Lottie) has no system decoder, so those stickers stay an emoji.
 */
object Anim {
    private val pool = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun playable(anim: String) = anim == "gif" || anim == "mp4" || anim == "webm" || anim == ""
    fun isVideo(anim: String) = anim == "mp4" || anim == "webm"

    /** Shows [path] in [iv]; [still] is the fallback for first-frame bitmaps. [alive] says the holder still wants it. */
    fun bind(iv: ImageView, path: String, anim: String, maxPx: Int, alive: () -> Boolean) {
        iv.setImageDrawable(null)
        if (isVideo(anim)) {
            pool.execute {
                val bmp = thumb(path, maxPx)
                main.post { if (alive() && bmp != null) iv.setImageBitmap(bmp) }
            }
            return
        }
        if (Build.VERSION.SDK_INT >= 28) {
            pool.execute {
                val d = try {
                    ImageDecoder.decodeDrawable(ImageDecoder.createSource(File(path))) { dec, info, _ ->
                        val k = maxPx.toFloat() / maxOf(info.size.width, info.size.height).coerceAtLeast(1)
                        if (k < 1f) dec.setTargetSize((info.size.width * k).toInt().coerceAtLeast(1), (info.size.height * k).toInt().coerceAtLeast(1))
                    }
                } catch (_: Throwable) { null }
                main.post {
                    if (alive() && d != null) {
                        iv.setImageDrawable(d)
                        (d as? AnimatedImageDrawable)?.let { it.repeatCount = AnimatedImageDrawable.REPEAT_INFINITE; it.start() }
                    }
                }
            }
        } else {
            Images.load(path, maxPx) { b -> if (alive()) iv.setImageBitmap(b) }
        }
    }

    /** Stops a running animation when its row is recycled. */
    fun release(iv: ImageView) {
        (iv.drawable as? AnimatedImageDrawable)?.stop()
        iv.setImageDrawable(null)
    }

    /** First frame with a small play triangle. */
    private fun thumb(path: String, maxPx: Int): Bitmap? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(path)
            val f = r.getFrameAtTime(0) ?: return null
            val k = maxPx.toFloat() / maxOf(f.width, f.height)
            val b = if (k < 1f) Bitmap.createScaledBitmap(f, (f.width * k).toInt().coerceAtLeast(1), (f.height * k).toInt().coerceAtLeast(1), true) else f.copy(Bitmap.Config.ARGB_8888, true)
            val c = Canvas(b)
            val s = minOf(b.width, b.height) / 5f
            val cx = b.width / 2f; val cy = b.height / 2f
            c.drawCircle(cx, cy, s * 0.9f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(120, 0, 0, 0) })
            val p = Path().apply { moveTo(cx - s * 0.3f, cy - s * 0.5f); lineTo(cx - s * 0.3f, cy + s * 0.5f); lineTo(cx + s * 0.55f, cy); close() }
            c.drawPath(p, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
            b
        } catch (_: Throwable) { null } finally { try { r.release() } catch (_: Throwable) {} }
    }

    /** Full-screen looping player (system decoder); tap anywhere to close. */
    fun playLoop(ctx: Context, path: String) {
        val d = Dialog(ctx, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val box = FrameLayout(ctx)
        val v = VideoView(ctx)
        v.setVideoPath(path)
        v.setOnPreparedListener { it.isLooping = true; it.setVolume(0f, 0f); v.start() }
        box.addView(v, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT, android.view.Gravity.CENTER))
        box.setOnClickListener { d.dismiss() }
        v.setOnClickListener { d.dismiss() }
        d.setContentView(box)
        d.setOnDismissListener { v.stopPlayback() }
        d.show()
    }
}
