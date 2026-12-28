package org.dx340.remote.sources

import java.security.MessageDigest

/** A public Now Playing descriptor can arrive in place of a Bitmap.
 * Keep a single attempt for the current recording. Do not keep a token,
 * inspect a queue or transfer a URL to a remote. Called on the main thread. */
internal class ApplePlaybackPicture {
    class Ticket internal constructor(val track: String, private val descriptor: ByteArray) {
        fun matches(value: String): Boolean = supported(value) &&
            descriptor.contentEquals(fingerprint(value))
    }
    private var current: Ticket? = null
    private var attempted = false
    private var key: String? = null

    fun clear() {
        current = null
        attempted = false
        key = null
    }

    fun select(track: String, descriptor: String): String? {
        if (!KEY.matches(track) || !supported(descriptor)) {
            clear()
            return null
        }
        if (current?.track != track || current?.matches(descriptor) != true) {
            clear()
            current = Ticket(track, fingerprint(descriptor))
        }
        return key
    }

    fun begin(): Ticket? {
        val ticket = current ?: return null
        if (attempted) return null
        attempted = true
        return ticket
    }

    fun complete(ticket: Ticket, allowed: Boolean, image: () -> String?): Boolean {
        if (current !== ticket || !attempted || key != null) return false
        if (!allowed) {
            clear()
            return false
        }
        key = image()?.takeIf(KEY::matches)
        return key != null
    }

    private companion object {
        const val PREFIX = "content://com.apple.android.music.provider.ArtworkProvider/"
        val KEY = Regex("[0-9a-f]{64}")
        fun supported(value: String) = value.startsWith(PREFIX) && value.length <= 1024
        fun fingerprint(value: String) = MessageDigest.getInstance("SHA-256").digest(value.toByteArray())
    }
}
