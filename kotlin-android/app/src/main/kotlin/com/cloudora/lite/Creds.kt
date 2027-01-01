package com.cloudora.lite

import java.security.MessageDigest

/** Reads the API id/hash from the obfuscated build blob (see rust/core/src/creds.rs). */
object Creds {
    private val pepper = "cloudora/creds/v1".toByteArray()

    private val decoded: Pair<Long, String>? by lazy { decode(BuildConfig.OBF) }

    fun id(): Long = decoded?.first ?: BuildConfig.API_ID
    fun hash(): String = decoded?.second ?: BuildConfig.API_HASH

    private fun keystream(salt: ByteArray, n: Int): ByteArray {
        val md = MessageDigest.getInstance("SHA-256")
        val out = java.io.ByteArrayOutputStream()
        var i = 0
        while (out.size() < n) {
            md.update(salt); md.update(pepper)
            md.update(byteArrayOf((i ushr 24).toByte(), (i ushr 16).toByte(), (i ushr 8).toByte(), i.toByte()))
            out.write(md.digest())
            i++
        }
        return out.toByteArray().copyOf(n)
    }

    private fun decode(blob: String): Pair<Long, String>? {
        if (blob.length < 46 || blob.length % 2 != 0) return null
        return try {
            val raw = ByteArray(blob.length / 2) { blob.substring(2 * it, 2 * it + 2).toInt(16).toByte() }
            val salt = raw.copyOfRange(0, 16)
            val cipher = raw.copyOfRange(16, raw.size)
            val ks = keystream(salt, cipher.size)
            val body = ByteArray(cipher.size) { (cipher[it].toInt() xor ks[it].toInt()).toByte() }
            val payload = body.copyOf(body.size - 4)
            val check = body.copyOfRange(body.size - 4, body.size)
            if (!MessageDigest.getInstance("SHA-256").digest(payload).copyOf(4).contentEquals(check)) return null
            val text = String(payload)
            val p = text.indexOf(':')
            text.substring(0, p).toLong() to text.substring(p + 1)
        } catch (_: Exception) { null }
    }
}
