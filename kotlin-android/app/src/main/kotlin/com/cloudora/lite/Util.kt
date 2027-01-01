package com.cloudora.lite

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.util.LruCache
import android.view.View
import java.text.DateFormat
import java.util.Calendar
import java.util.Date
import java.util.concurrent.Executors

fun Context.dp(v: Int): Int = (v * resources.displayMetrics.density + 0.5f).toInt()

fun roundRect(color: Int, radiusPx: Float): GradientDrawable =
    GradientDrawable().apply {
        setColor(color)
        cornerRadius = radiusPx
    }

fun oval(color: Int): GradientDrawable = GradientDrawable().apply {
    shape = GradientDrawable.OVAL
    setColor(color)
}

/** Decodes images off the main thread with a small byte-bounded cache. */
object Images {
    private val cache = object : LruCache<String, Bitmap>(12 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount
    }
    private val pool = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())

    fun cached(path: String, max: Int): Bitmap? = cache.get("$path@$max")

    fun load(path: String, max: Int, done: (Bitmap?) -> Unit) {
        cached(path, max)?.let { done(it); return }
        pool.execute {
            val bmp = decode(path, max)
            if (bmp != null) cache.put("$path@$max", bmp)
            main.post { done(bmp) }
        }
    }

    private fun decode(path: String, max: Int): Bitmap? = try {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= max || bounds.outHeight / (sample * 2) >= max) sample *= 2
        BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
    } catch (_: Throwable) {
        null
    }
}

/** Round avatar: the photo when present, otherwise the initial on the accent colour. */
class AvatarView(ctx: Context) : View(ctx) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val clip = Path()
    private var letter = ""
    private var bitmap: Bitmap? = null
    private var bg = 0
    private var fg = 0
    private var tag2 = ""

    fun bind(title: String, path: String, accent: Int, accentText: Int) {
        letter = title.codePoints().findFirst().let { if (it.isPresent) String(Character.toChars(it.asInt)).uppercase() else "" }
        bg = accent
        fg = accentText
        bitmap = null
        tag2 = path
        invalidate()
        if (path.isNotEmpty()) {
            Images.load(path, 128) { b ->
                if (tag2 == path) {
                    bitmap = b
                    invalidate()
                }
            }
        }
    }

    override fun onDraw(c: Canvas) {
        val r = minOf(width, height) / 2f
        val b = bitmap
        if (b != null) {
            clip.reset()
            clip.addCircle(width / 2f, height / 2f, r, Path.Direction.CW)
            c.save()
            c.clipPath(clip)
            c.drawBitmap(b, null, RectF(0f, 0f, width.toFloat(), height.toFloat()), paint)
            c.restore()
        } else {
            paint.color = bg
            c.drawCircle(width / 2f, height / 2f, r, paint)
            paint.color = fg
            paint.textSize = r * 0.9f
            paint.textAlign = Paint.Align.CENTER
            c.drawText(letter, width / 2f, height / 2f - (paint.descent() + paint.ascent()) / 2f, paint)
        }
    }
}

object Times {
    private fun sameDay(a: Calendar, b: Calendar) =
        a.get(Calendar.YEAR) == b.get(Calendar.YEAR) && a.get(Calendar.DAY_OF_YEAR) == b.get(Calendar.DAY_OF_YEAR)

    fun clock(ctx: Context, unix: Long): String =
        android.text.format.DateFormat.getTimeFormat(ctx).format(Date(unix * 1000))

    fun isDifferentDay(a: Long, b: Long): Boolean {
        val x = Calendar.getInstance().apply { timeInMillis = a * 1000 }
        val y = Calendar.getInstance().apply { timeInMillis = b * 1000 }
        return !sameDay(x, y)
    }

    /** "Today" / "Yesterday" / localized short date. */
    fun dayLabel(ctx: Context, unix: Long): String {
        val d = Calendar.getInstance().apply { timeInMillis = unix * 1000 }
        val now = Calendar.getInstance()
        if (sameDay(d, now)) return ctx.getString(R.string.today)
        now.add(Calendar.DAY_OF_YEAR, -1)
        if (sameDay(d, now)) return ctx.getString(R.string.yesterday)
        return DateFormat.getDateInstance(DateFormat.MEDIUM).format(d.time)
    }

    /** Chat-list time: clock today, otherwise the day label. */
    fun listTime(ctx: Context, unix: Long): String {
        if (unix <= 0) return ""
        val d = Calendar.getInstance().apply { timeInMillis = unix * 1000 }
        return if (sameDay(d, Calendar.getInstance())) clock(ctx, unix) else dayLabel(ctx, unix)
    }
}

/** 950, 1.2K, 3.4M (view counters). */
fun compactCount(n: Long): String = when {
    n < 1_000 -> n.toString()
    n < 1_000_000 -> String.format("%.1fK", n / 1_000.0).replace(".0K", "K")
    else -> String.format("%.1fM", n / 1_000_000.0).replace(".0M", "M")
}

fun fileSize(bytes: Long): String = when {
    bytes < 1024 -> "$bytes B"
    bytes < 1024 * 1024 -> "${bytes / 1024} KB"
    bytes < 1024L * 1024 * 1024 -> String.format("%.1f MB", bytes / 1048576.0)
    else -> String.format("%.1f GB", bytes / 1073741824.0)
}
