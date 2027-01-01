package com.cloudora.lite

import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

/** JNI bridge to TDLib's JSON interface (see cpp/tdjni.cpp). */
object TdNative {
    init {
        System.loadLibrary("tdjni")
    }

    @JvmStatic external fun create(): Int
    @JvmStatic external fun send(clientId: Int, request: ByteArray)
    @JvmStatic external fun receive(timeoutSeconds: Double): ByteArray?
    @JvmStatic external fun execute(request: ByteArray): ByteArray?
}

/**
 * One TDLib client. Replies are matched by "@extra"; everything else is an
 * update. Callbacks run on the receiver thread: hop to the main thread before
 * touching UI or the [Store].
 */
class TdClient(private val onUpdate: (JSONObject) -> Unit) {
    private val clientId = TdNative.create()
    private val pending = ConcurrentHashMap<Long, (JSONObject) -> Unit>()
    private val nextId = AtomicLong(1)

    @Volatile
    private var running = true

    init {
        // Quiet TDLib's own log: it costs I/O and we do not read it.
        TdNative.execute("""{"@type":"setLogVerbosityLevel","new_verbosity_level":1}""".toByteArray())
        thread(name = "td-receive", isDaemon = true) {
            while (running) {
                val bytes = TdNative.receive(1.0) ?: continue
                val obj = try {
                    JSONObject(String(bytes, Charsets.UTF_8))
                } catch (_: Exception) {
                    continue
                }
                val extra = obj.optLong("@extra", 0L)
                val cb = if (extra != 0L) pending.remove(extra) else null
                if (cb != null) cb(obj) else onUpdate(obj)
            }
        }
    }

    fun send(request: JSONObject, callback: ((JSONObject) -> Unit)? = null) {
        if (callback != null) {
            val id = nextId.getAndIncrement()
            request.put("@extra", id)
            pending[id] = callback
        }
        TdNative.send(clientId, request.toString().toByteArray(Charsets.UTF_8))
    }

    /** Blocking request; call only from a background thread. */
    fun call(request: JSONObject, timeoutMs: Long = 20000): JSONObject? {
        val latch = java.util.concurrent.CountDownLatch(1)
        var out: JSONObject? = null
        send(request) { out = it; latch.countDown() }
        return if (latch.await(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS)) out else null
    }

    fun stop() {
        running = false
    }
}

/** `{"@type": type, k1: v1, ...}` */
fun req(type: String, vararg pairs: Pair<String, Any?>): JSONObject {
    val o = JSONObject().put("@type", type)
    for ((k, v) in pairs) o.put(k, v)
    return o
}

fun JSONObject.kind(): String = optString("@type", "")
fun JSONObject.obj(key: String): JSONObject = optJSONObject(key) ?: JSONObject()
fun JSONObject.str(key: String): String = if (has(key) && !isNull(key)) optString(key, "") else ""
