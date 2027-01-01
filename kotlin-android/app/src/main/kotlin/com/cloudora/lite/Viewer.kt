package com.cloudora.lite

import android.app.Dialog
import android.content.Context
import android.graphics.Matrix
import android.graphics.Color
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.ViewGroup
import android.widget.ImageView

/** Full-screen photo with pinch-to-zoom, drag and double-tap reset. Loaded at 1600 px, freed on close. */
object PhotoViewer {
    fun show(ctx: Context, path: String) {
        val dialog = Dialog(ctx, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val view = object : ImageView(ctx) {
            private val m = Matrix()
            private var scale = 1f
            private var lastX = 0f
            private var lastY = 0f
            private var drag = false
            private val detector = ScaleGestureDetector(ctx, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
                override fun onScale(d: ScaleGestureDetector): Boolean {
                    val f = (scale * d.scaleFactor).coerceIn(1f, 8f) / scale
                    scale *= f
                    m.postScale(f, f, d.focusX, d.focusY)
                    imageMatrix = m
                    return true
                }
            })
            private val taps = android.view.GestureDetector(ctx, object : android.view.GestureDetector.SimpleOnGestureListener() {
                override fun onDoubleTap(e: MotionEvent): Boolean {
                    scale = 1f
                    m.reset()
                    fit()
                    return true
                }
                override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                    if (scale == 1f) dialog.dismiss()
                    return true
                }
            })

            fun fit() {
                val d = drawable ?: return
                m.reset()
                val s = minOf(width.toFloat() / d.intrinsicWidth, height.toFloat() / d.intrinsicHeight)
                m.postScale(s, s)
                m.postTranslate((width - d.intrinsicWidth * s) / 2f, (height - d.intrinsicHeight * s) / 2f)
                imageMatrix = m
            }

            override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) {
                super.onSizeChanged(w, h, ow, oh)
                fit()
            }

            override fun onTouchEvent(e: MotionEvent): Boolean {
                detector.onTouchEvent(e)
                taps.onTouchEvent(e)
                when (e.actionMasked) {
                    MotionEvent.ACTION_DOWN -> { lastX = e.x; lastY = e.y; drag = true }
                    MotionEvent.ACTION_MOVE -> if (drag && scale > 1f && !detector.isInProgress && e.pointerCount == 1) {
                        m.postTranslate(e.x - lastX, e.y - lastY)
                        imageMatrix = m
                        lastX = e.x
                        lastY = e.y
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> drag = false
                }
                return true
            }
        }
        view.scaleType = ImageView.ScaleType.MATRIX
        view.setBackgroundColor(Color.BLACK)
        dialog.setContentView(view, ViewGroup.LayoutParams(-1, -1))
        dialog.setOnDismissListener { view.setImageDrawable(null) }
        Images.load(path, 1600) { b -> view.setImageBitmap(b); view.post { view.fit() } }
        dialog.show()
    }
}
