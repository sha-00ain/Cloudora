package com.cloudora.lite

import android.app.AlertDialog
import android.content.Context
import android.widget.Toast

/** Privacy and security: who sees what, devices, blocked users, storage. Plain dialogs, no extra views. */
object Privacy {
    private val labels = intArrayOf(R.string.last_seen_priv, R.string.photo_priv, R.string.calls_priv, R.string.forwards_priv)

    private fun level(ctx: Context, l: Int) =
        ctx.getString(intArrayOf(R.string.everybody, R.string.my_contacts, R.string.nobody)[l.coerceIn(0, 2)])

    fun show(ctx: Context, session: Session) {
        val levels = IntArray(4) { 2 }
        var left = 5
        var files = 0L
        var db = 0L
        fun ready() {
            if (--left > 0) return
            val items = ArrayList<String>()
            for (i in 0..3) items.add("${ctx.getString(labels[i])}: ${level(ctx, levels[i])}")
            items.add(ctx.getString(R.string.sessions))
            items.add(ctx.getString(R.string.blocked_users))
            items.add("${ctx.getString(R.string.storage)}: ${ctx.getString(R.string.storage_used, fileSize(files), fileSize(db))}")
            AlertDialog.Builder(ctx).setTitle(R.string.privacy_security).setItems(items.toTypedArray()) { _, i ->
                when (i) {
                    in 0..3 -> {
                        session.setPrivacy(i, (levels[i] + 1) % 3) // everybody > contacts > nobody > ...
                        // Give TDLib a moment, then redraw with the new value.
                        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({ show(ctx, session) }, 400)
                    }
                    4 -> sessions(ctx, session)
                    5 -> blocked(ctx, session)
                    else -> clearCache(ctx, session)
                }
            }.show()
        }
        for (i in 0..3) session.loadPrivacy(i) { levels[i] = it; ready() }
        session.loadStorage { f, d -> files = f; db = d; ready() }
    }

    private fun sessions(ctx: Context, session: Session) {
        session.loadSessions { list ->
            val items = list.map { "${it.device} · ${it.app} · " + if (it.current) ctx.getString(R.string.this_device) else Times.listTime(ctx, it.lastActive) }.toMutableList()
            val others = list.size > 1
            if (others) items.add(ctx.getString(R.string.end_other_sessions))
            AlertDialog.Builder(ctx).setTitle(R.string.sessions).setItems(items.toTypedArray()) { _, i ->
                if (others && i == list.size) {
                    session.endOtherSessions { sessions(ctx, session) }
                } else if (!list[i].current) {
                    session.endSession(list[i].id) { sessions(ctx, session) }
                }
            }.setNegativeButton(android.R.string.cancel, null).show()
        }
    }

    private fun blocked(ctx: Context, session: Session) {
        session.loadBlocked { list ->
            if (list.isEmpty()) {
                Toast.makeText(ctx, R.string.no_blocked, Toast.LENGTH_SHORT).show()
                return@loadBlocked
            }
            AlertDialog.Builder(ctx).setTitle(R.string.blocked_users)
                .setItems(list.map { "${it.second} — ${ctx.getString(R.string.unblock)}" }.toTypedArray()) { _, i ->
                    session.unblock(list[i].first) { blocked(ctx, session) }
                }.show()
        }
    }

    private fun clearCache(ctx: Context, session: Session) {
        AlertDialog.Builder(ctx).setMessage(R.string.clear_cache)
            .setPositiveButton(android.R.string.ok) { _, _ -> session.clearCache { show(ctx, session) } }
            .setNegativeButton(android.R.string.cancel, null).show()
    }
}
